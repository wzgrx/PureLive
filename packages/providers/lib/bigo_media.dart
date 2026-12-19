part of 'astra_providers.dart';

/// BIGO's public web stream uses two 188-byte MPEG-TS packets at the
/// start of each media object. Read only the format declared in that
/// object's own public media playlist. Never carry it across reloads.
final class _BigoPackets implements HlsPacketReader {
  const _BigoPackets();
  @override
  String get tag=>'#EXT-X-BIGO-WEB-PROTECTION';

  @override
  HlsPacketLayout read(String attributes) {
    final fields=<String,String>{};
    for (final item in attributes.split(',')) {
      final equal=item.indexOf('=');
      if (equal<1) throw const FormatException('BIGO 分片属性不完整');
      final name=item.substring(0,equal).trim().toUpperCase();
      final value=item.substring(equal+1).trim();
      if (name.isEmpty || value.isEmpty || fields.containsKey(name)) {
        throw const FormatException('BIGO 分片属性冲突');
      }
      fields[name]=value;
    }
    final text=fields['SEED']??'';
    final number=RegExp(r'^[0-9]{1,10}$').hasMatch(text)?int.tryParse(text):null;
    if (number==null || number>0xffffffff ||
        fields.containsKey('VERSION') && fields['VERSION']!='1') {
      throw const FormatException('BIGO 分片格式不支持');
    }
    return _BigoTsLayout(number);
  }
}

final class _BigoTsLayout implements HlsPacketLayout {
  _BigoTsLayout(int seed):identity='bigo-ts-v1-'+seed.toRadixString(16) {
    // Prepare each packet's 16-byte header table only once per playlist.
    // Each read then depends solely on the position in the media object.
    for (var packet=0;packet<2;packet++) {
      var state=(seed^((packet+1)*0x9e3779b9)).toUnsigned(32);
      if (state==0) state=0x6d2b79f5;
      for (var i=0;i<16;i++) {
        state=(state^(state<<13)).toUnsigned(32);
        state^=state>>17;
        state=(state^(state<<5)).toUnsigned(32);
        final value=state&0xff;
        _header[16*packet+i]=value==0?0xa5:value;
      }
    }
  }

  final _header=Uint8List(32);
  @override
  final String identity;
  @override
  int get prefixLength=>376;

  @override
  void normalize(int offset,Uint8List bytes) {
    if (offset<0 || offset+bytes.length>prefixLength) {
      throw const FormatException('BIGO 分片范围无效');
    }
    for (var packet=0;packet<2;packet++) {
      final start=188*packet;
      final first=max(offset,start),end=min(offset+bytes.length,start+16);
      for (var i=first;i<end;i++) {
        bytes[i-offset]^=_header[packet*16+i-start];
      }
      if (first==start && first<end && bytes[start-offset]!=0x47) {
        throw const FormatException('BIGO 传输流包头无效');
      }
    }
  }
}

/// Only the decoder or the writer that requested this playlist may own it.
/// Stale resolutions (e.g. a user hops to a different room) close on expiry.
final class _BigoDelivery implements DedicatedInput {
  _BigoDelivery(this.playlist) {
    _idle=Timer(const Duration(seconds:30),abandon);
  }
  final LocalPlaylist playlist;
  late final Timer _idle;
  bool _claimed=false,_closed=false;

  @override
  void abandon() {
    if (!_claimed) _close();
  }

  void _close() {
    if (_closed) return;
    _closed=true;
    _idle.cancel();
    playlist.close().ignore();
  }

  @override
  void Function() acquire() {
    if (_closed || _claimed) throw const Failure(Problem.transport,'请重新打开 BIGO 直播');
    _claimed=true;
    _idle.cancel();
    return _close;
  }
}
