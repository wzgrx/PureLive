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
  int _written=0,_pieceStart=0;
  int _blocks=0;
  int get _capacity=>packets*188;

  Future<void> _open() async {
    _pieceStart=_written;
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
  Future<void> checkpoint(int expected) async {
    await _flush();
    if (_broken || _written!=expected || _output==null) {
      throw const Failure(Problem.decoder,'录制分段长度不一致，已保留原片');
    }
    await _output!.flush();
  }

  Future<void> close({void Function(double)? onProgress}) async {
    await _closePart();
    if(!_broken && _written>0) {
      await join(base,onProgress:onProgress,expected:_written);
      if(await base.length()!=_written) throw const Failure(Problem.decoder,'录制分段长度不一致，已保留原片');
    }
  }

  static Future<bool> _matches(File base,File piece,int offset,int bytes,void Function(int) report) async {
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
          report(offset+bytes-remain);
        }
        return true;
      } finally {await right.close();}
    } finally {await left.close();}
  }

  /// After an interrupted join, a confirmed prefix must end before every
  /// surviving piece. Never accept an overlap or infer the offset of a gap.
  static Future<bool> prefixBeforePieces(File base,int confirmed) async {
    if (confirmed<=0) return false;
    final prefix=base.path+'.chunk-';
    var found=false;
    await for (final entry in base.parent.list(followLinks:false)) {
      if (!entry.path.startsWith(prefix)) continue;
      final raw=entry.path.substring(prefix.length);
      final start=int.tryParse(raw);
      if (entry is! File || start==null || start.toString()!=raw || start<confirmed) return false;
      found=true;
    }
    return found;
  }

  /// If the process died while appending a piece, verify the overlap and
  /// copy only its suffix. Preflight the *whole* chain before retiring even
  /// one offset: a later gap or an invalid tail must leave the set intact.
  static Future<void> join(File base,{void Function(double)? onProgress,int? expected}) async {
    const changed=Failure(Problem.decoder,'合并尚未完成，原始分段已保留');
    const gap=Failure(Problem.decoder,'录制分段缺失，已保留已有文件');
    Future<FileStat> snapshot(File file) async {
      if(await FileSystemEntity.type(file.path,followLinks:false)!=FileSystemEntityType.file) throw changed;
      final stat=await file.stat();
      if(stat.type!=FileSystemEntityType.file) throw changed;
      return stat;
    }
    Future<void> verify(File file,FileStat before) async {
      final now=await snapshot(file);
      if(now.size!=before.size || now.modified!=before.modified) throw changed;
    }

    var saved=await snapshot(base);
    final prefix=base.path+'.chunk-';
    final parts=<int,({File file,FileStat stat})>{};
    await for(final entity in base.parent.list(followLinks:false)) {
      if(!entity.path.startsWith(prefix)) continue;
      final suffix=entity.path.substring(prefix.length);
      final start=int.tryParse(suffix);
      if(entity is! File || start==null || start<=0 || start.toString()!=suffix) throw gap;
      parts[start]=(file:entity,stat:await snapshot(entity));
    }
    if(parts.isEmpty) return;
    final offsets=parts.keys.toList()..sort();
    var total=saved.size;
    for(final start in offsets) {
      final length=parts[start]!.stat.size;
      // Only the first surviving piece can overlap the joined base.
      if(start>total || start!=offsets.first && start!=total ||
          length==0 && (start!=total || start!=offsets.last) ||
          start+length<total) throw gap;
      total=start+length;
    }
    if(total<=0 || expected!=null && total!=expected) throw gap;
    // Keep the final percentage for publication after the file is sealed.
    void report(int bytes)=>onProgress?.call((bytes/total).clamp(0.0,0.99).toDouble());
    report(offsets.first);
    for(final start in offsets) {
      final part=parts[start]!;
      final piece=part.file,length=part.stat.size;
      await verify(base,saved);
      await verify(piece,part.stat);
      final overlap=saved.size-start;
      if(overlap>0 && !await _matches(base,piece,start,overlap,report)) {
        throw const Failure(Problem.decoder,'分段与原片不匹配，未覆盖已有内容');
      }
      if(overlap<length) {
        await verify(base,saved);
        final out=await base.open(mode:FileMode.append);
        try {
          if(await out.length()!=saved.size) throw changed;
          var written=overlap;
          await for(final block in piece.openRead(overlap,length)) {
            await out.writeFrom(block);
            written+=block.length;
            report(start+written);
          }
          if(written!=length || await out.length()!=start+length) throw changed;
          await out.flush();
        } finally {await out.close();}
        saved=await snapshot(base);
      }
      await verify(piece,part.stat);
      await verify(base,saved);
      if(saved.size!=start+length) throw changed;
      await piece.delete();
    }
  }
}
