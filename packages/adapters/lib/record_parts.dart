part of 'recordings.dart';

/// Segments are pieces of one byte stream, not standalone videos. Splitting
/// at the transport layer preserves FLV tags, fragmented MP4 boxes and TS
/// packets even if a boundary falls inside one of them.
class _CaptureWriter {
  _CaptureWriter(this.base,this.span,this.packets);
  final File base;
  final Duration span;
  final int packets;
  final _elapsed=Stopwatch();
  final _batchAge=Stopwatch();
  final _buffer=BytesBuilder(copy:false);
  RandomAccessFile? _output;
  bool _broken=false;
  int _written=0;
  int _blocks=0;
  int get _capacity=>packets*188;

  Future<void> _open() async {
    final next=_written==0?base:File(base.path+'.chunk-'+_written.toString());
    await next.create(exclusive:true);
    _output=await next.open(mode:FileMode.write);
    _elapsed..reset()..start();
  }

  Future<void> _flush() async {
    if(_buffer.isEmpty) return;
    final data=_buffer.takeBytes();
    _blocks=0;
    try {
      await _output!.writeFrom(data);
      _written+=data.length;
      _batchAge.reset();
    } catch (_) {
      _broken=true;
      rethrow;
    }
  }
  Future<void> _closePart() async {
    final file=_output;
    if(file==null) return;
    try {
      if(!_broken) await _flush();
      await file.flush();
    } finally {
      _output=null;
      await file.close();
    }
  }

  Future<void> add(List<int> chunk) async {
    if(chunk.isEmpty) return;
    if(_elapsed.elapsed>=span) await _closePart();
    if(_output==null) await _open();
    if(_buffer.isEmpty) _batchAge..reset()..start();
    _buffer.add(chunk);
    _blocks++;
    if(_blocks>=packets || _buffer.length>=_capacity ||
        _batchAge.elapsedMilliseconds>=350 || _written==0) await _flush();
  }
  Future<void> close() async {
    await _closePart();
    if(!_broken && _written>0) {
      await join(base);
      if(await base.length()!=_written) throw const Failure(Problem.decoder,'录制分段长度不一致，已保留原片');
    }
  }

  static Future<bool> _matches(File base,File piece,int offset,int bytes) async {
    final left=await base.open();
    try {
      final right=await piece.open();
      try {
        await left.setPosition(offset);
        var remain=bytes;
        while(remain>0) {
          final take=remain.clamp(1,131072);
          final a=await left.read(take);
          final b=await right.read(take);
          if(a.length!=take || b.length!=take) return false;
          for(var i=0;i<take;i++) {
            if(a[i]!=b[i]) return false;
          }
          remain-=take;
        }
        return true;
      } finally {await right.close();}
    } finally {await left.close();}
  }

  /// The start offset is part of each file name. If the app was closed
  /// mid-append, compare the overlap before appending the missing suffix.
  static Future<void> join(File base) async {
    if(await FileSystemEntity.type(base.path,followLinks:false)!=FileSystemEntityType.file) return;
    final prefix=base.path+'.chunk-';
    final parts=<int,File>{};
    await for(final entity in base.parent.list(followLinks:false)) {
      if(entity is! File || !entity.path.startsWith(prefix)) continue;
      final suffix=entity.path.substring(prefix.length);
      final start=int.tryParse(suffix);
      if(start!=null && start>0 && start.toString()==suffix) parts[start]=entity;
    }
    for(final start in parts.keys.toList()..sort()) {
      final piece=parts[start]!;
      final length=await piece.length();
      final current=await base.length();
      if(current<start || length<=0) throw const Failure(Problem.decoder,'录制分段缺失，已保留已有文件');
      final overlap=(current-start).clamp(0,length);
      if(overlap>0 && !await _matches(base,piece,start,overlap)) {
        throw const Failure(Problem.decoder,'分段与原片不匹配，未覆盖已有内容');
      }
      if(overlap<length) {
        final out=await base.open(mode:FileMode.append);
        try {
          if(await out.length()!=current) throw const Failure(Problem.decoder,'录制文件仍在变化');
          await for(final block in piece.openRead(overlap)) {
            await out.writeFrom(block);
          }
          await out.flush();
        } finally {await out.close();}
      }
      if(await base.length()<start+length || await piece.length()!=length) {
        throw const Failure(Problem.decoder,'合并尚未完成，原始分段已保留');
      }
      await piece.delete();
    }
  }
}
