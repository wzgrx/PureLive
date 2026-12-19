part of 'recordings.dart';

/// Network callbacks are arbitrary byte slices. Hold only the unfinished FLV
/// tag or transport packet across callbacks so a user stop has a clean boundary.
sealed class _DirectFrames {
  Iterable<Uint8List> add(Uint8List data);
  bool get hasTail;
}

final class _FlvFrames extends _DirectFrames {
  Uint8List _head=Uint8List(9);
  int _filled=0,_remaining=0;
  final _unit=BytesBuilder(copy:false);
  bool _header=true;
  @override
  bool get hasTail=>_filled!=0 || _remaining!=0 || _unit.isNotEmpty;

  @override
  Iterable<Uint8List> add(Uint8List data) sync* {
    var i=0;
    while (i<data.length) {
      if (_filled<_head.length) {
        final count=(data.length-i).clamp(0,_head.length-_filled);
        _head.setRange(_filled,_filled+count,data,i);
        _filled+=count;
        i+=count;
        if (_filled<_head.length) return;
        if (_header) {
          final offset=ByteData.sublistView(_head).getUint32(5);
          if (offset<9 || offset>1048576) throw const FormatException('FLV 文件头无效');
          _remaining=offset-9+4;
        } else {
          // Size excludes the 11-byte header and the following PreviousTagSize.
          _remaining=(_head[1]<<16)+(_head[2]<<8)+_head[3]+4;
        }
        _unit.add(_head);
      }
      final take=(data.length-i).clamp(0,_remaining);
      if (take!=0) _unit.add(Uint8List.sublistView(data,i,i+take));
      i+=take;
      _remaining-=take;
      if (_remaining!=0) return;
      _head=Uint8List(11);
      _filled=0;
      if (_header) {
        // Do not publish a file containing just the header.
        _header=false;
      } else {
        yield _unit.takeBytes();
      }
    }
  }
}

final class _TransportFrames extends _DirectFrames {
  Uint8List _tail=Uint8List(0);
  int _packet=0;
  int get packet=>_packet;
  @override
  bool get hasTail=>_tail.isNotEmpty;
  @override
  Iterable<Uint8List> add(Uint8List data) sync* {
    final bytes=_tail.isEmpty ? data : (BytesBuilder(copy:false)..add(_tail)..add(data)).takeBytes();
    if (_packet==0) {
      if (bytes.length<409) {
        _tail=bytes;
        return;
      }
      for (final size in const [188,204,192]) {
        if (bytes[size]==0x47 && bytes[size*2]==0x47) {
          _packet=size;
          break;
        }
      }
      if (_packet==0) throw const FormatException('未识别到 TS 包边界');
    }
    final end=bytes.length-bytes.length%_packet;
    for (var i=0;i<end;i+=_packet) {
      if (bytes[i]!=0x47) {
        // The HTTP chunk is not a media boundary. Commit the complete
        // packets preceding a bad sync byte, then stop without resyncing.
        if (i>0) yield Uint8List.sublistView(bytes,0,i);
        throw const Failure(Problem.transport,'TS 数据包中断，已保留完整部分');
      }
    }
    // A few trailing bytes should not retain a multi-megabyte HTTP block.
    _tail=bytes.sublist(end);
    if (end!=0) yield Uint8List.sublistView(bytes,0,end);
  }
}

extension _DirectWrite on _Capture {
  Future<void> _direct(List<int> piece,String ext) async {
    final frames=_framing;
    if (frames==null) {
      await _write(piece,ext);
      return;
    }
    final data=piece is Uint8List ? piece : Uint8List.fromList(piece);
    BytesBuilder? leading;
    for (final unit in frames.add(data)) {
      if (stopped) return;
      // probe() waits for the complete first ADTS frame in this same
      // block. Its ID3 prefix alone must not start a take or a checkpoint.
      if (frames is _AdtsFrames && bytes==0 && _AdtsFrames.tag(unit,0)) {
        (leading??=BytesBuilder(copy:false)).add(unit);
        continue;
      }
      var block=unit;
      if (leading!=null) {
        leading.add(unit);
        block=leading.takeBytes();
        leading=null;
      }
      final free=limit-bytes;
      final cut=limit>0 && free<block.length;
      if (cut) {
        if (frames is _TransportFrames && free>=frames.packet) {
          block=Uint8List.sublistView(block,0,free-free%frames.packet);
        } else {
          if (bytes==0) throw const Failure(Problem.unsupported,'首个完整数据单元超过录制上限');
          limited=true;
          stop();
          return;
        }
      }
      _writingSegment=true;
      await _write(block,ext);
      _writingSegment=false;
      _hasSegments=true;
      if (cut) {
        limited=true;
        stop();
        return;
      }
    }
    await this._checkpoint(segmented:false);
  }
}
