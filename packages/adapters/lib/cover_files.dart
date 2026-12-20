part of 'covers.dart';

/// URL keys and service responses are never used as paths. A file contains
/// only an expiry timestamp and the encoded image. Playback files, downloads
/// and the app database do not share this directory.
final class _CoverFiles {
  _CoverFiles(this.location);
  final Future<Directory> Function() location;
  static const capacity=96*1024*1024;
  static const largest=4*1024*1024;
  static final _owned=RegExp(r'^[0-9a-f]{64}\.(?:img|[0-9]+\.partial)$');
  Future<void> _tail=Future.value();
  int _queued=0,_batch=0,_remaining=0,_slots=0;
  int _epoch=0;
  bool closed=false;

  static bool eligible(Uri uri)=>uri.scheme=='https' && uri.port==443 &&
      !uri.hasQuery && !uri.hasFragment && uri.userInfo.isEmpty &&
      uri.host.isNotEmpty && !uri.host.endsWith('.local') && uri.host.contains('.') &&
      InternetAddress.tryParse(uri.host)==null;
  static String _id(Uri uri)=>sha256.convert(utf8.encode(uri.toString())).toString();

  Future<Directory> _folder() async {
    final base=await location();
    final folder=Directory.fromUri(base.uri.resolve('purelive-astra-images/'));
    final type=await FileSystemEntity.type(folder.path,followLinks:false);
    if (type==FileSystemEntityType.notFound) await folder.create(recursive:true);
    if (await FileSystemEntity.type(folder.path,followLinks:false)!=FileSystemEntityType.directory) {
      throw const FileSystemException('Image cache is unavailable');
    }
    return folder;
  }

  Future<(Uint8List,DateTime)?> read(Uri uri,{required bool Function() abandoned}) async {
    if (closed || _clearing || !eligible(uri) || abandoned()) return null;
    final epoch=_epoch;
    bool retired()=>closed || epoch!=_epoch || abandoned();
    RandomAccessFile? handle;
    try {
      final folder=await _folder();
      if(retired()) return null;
      final file=File.fromUri(folder.uri.resolve(_id(uri)+'.img'));
      if (await FileSystemEntity.type(file.path,followLinks:false)!=FileSystemEntityType.file ||
          retired()) return null;
      final input=await file.open();
      handle=input;
      final length=await input.length();
      if (length<=8 || length>largest+8 || retired()) return null;
      // Read only the fixed header until freshness is known. One file handle
      // keeps a concurrent atomic replacement from mixing expiry and payload.
      final header=await input.read(8);
      if(header.length!=8 || retired()) return null;
      final expires=ByteData.sublistView(header).getInt64(0);
      final remaining=expires-DateTime.now().millisecondsSinceEpoch;
      if (remaining<=0 || remaining>const Duration(hours:12).inMilliseconds) return null;
      final bytes=Uint8List(length-8);
      var offset=0;
      while(offset<bytes.length) {
        final end=offset+131072<bytes.length?offset+131072:bytes.length;
        final count=await input.readInto(bytes,offset,end);
        if(count<=0 || retired()) return null;
        offset+=count;
      }
      return (bytes,DateTime.fromMillisecondsSinceEpoch(expires));
    } catch (_) {return null;}
    finally {
      try {await handle?.close();} catch (_) {}
    }
  }

  void forget(Uri uri) {
    if(closed || _clearing || !eligible(uri)) return;
    final stamp=_epoch;
    _tail=_tail.then((_) async {
      try {
        if(closed || stamp!=_epoch) return;
        final folder=await _folder();
        final file=File.fromUri(folder.uri.resolve(_id(uri)+'.img'));
        if(await FileSystemEntity.type(file.path,followLinks:false)==FileSystemEntityType.file &&
            !closed && stamp==_epoch) await file.delete();
      } catch (_) { /* A failed eviction must not block the next write. */ }
    });
  }

  void store(Uri uri,Uint8List image,Duration lifetime) {
    if (closed || _clearing || lifetime<=Duration.zero || !eligible(uri) || image.length>largest ||
        _queued+image.length>8*1024*1024) return;
    final stamp=_epoch;
    final expiry=DateTime.now().add(lifetime).millisecondsSinceEpoch;
    _queued+=image.length;
    _tail=_tail.then((_) async {
      File? owned;
      try {
        if (closed || stamp!=_epoch) return;
        final folder=await _folder();
        final key=_id(uri);
        final temp=File.fromUri(folder.uri.resolve(
            key+'.'+DateTime.now().microsecondsSinceEpoch.toString()+'.partial'));
        await temp.create(exclusive:true);
        owned=temp;
        final output=await temp.open(mode:FileMode.append);
        try {
          final header=ByteData(8)..setInt64(0,expiry);
          await output.writeFrom(header.buffer.asUint8List());
          await output.writeFrom(image);
        } finally {await output.close();}
        final target=File.fromUri(folder.uri.resolve(key+'.img'));
        final kind=await FileSystemEntity.type(target.path,followLinks:false);
        if (closed || stamp!=_epoch ||
            kind!=FileSystemEntityType.file && kind!=FileSystemEntityType.notFound) return;
        await temp.rename(target.path);
        owned=null;
        _remaining-=image.length+8;
        _slots--;
        if (_remaining<0 || _slots<0 || ++_batch>=48) {
          final total=await _scan(folder,trim:true);
          _batch=0;
          _remaining=capacity-total.bytes;
          _slots=900-total.entries;
        }
      } catch (_) {
        // A cache miss must never interrupt an already delivered picture.
      } finally {
        _queued-=image.length;
        if (owned!=null) {try {await owned.delete();} catch (_) {}}
      }
    });
  }

  Future<({int bytes,int entries})> _scan(Directory dir,{bool trim=false,bool clear=false}) async {
    final rows=<(File,FileStat)>[];
    var bytes=0;
    final now=DateTime.now();
    await for (final entry in dir.list(followLinks:false)) {
      if (entry is! File || !_owned.hasMatch(entry.uri.pathSegments.last)) continue;
      final stat=await entry.stat();
      if (stat.type!=FileSystemEntityType.file) continue;
      if (entry.path.endsWith('.partial') && now.difference(stat.modified)<const Duration(hours:1)) continue;
      rows.add((entry,stat));
      bytes+=stat.size;
    }
    var count=rows.length;
    if (trim || clear) {
      rows.sort((a,b)=>a.$2.modified.compareTo(b.$2.modified));
      for (final row in rows) {
        if (!clear && bytes<=capacity*9~/10 && count<=810 &&
            now.difference(row.$2.modified)<const Duration(hours:12)) break;
        try {
          if (await FileSystemEntity.type(row.$1.path,followLinks:false)!=FileSystemEntityType.file) continue;
          await row.$1.delete();
          count--;
          bytes-=row.$2.size;
        } on FileSystemException { /* Report any remaining entries. */ }
      }
    }
    return (bytes:bytes,entries:count);
  }

  bool _clearing=false;
  Future<({int bytes,int entries})> measure(bool clear) async {
    if (clear) {
      _epoch++;
      _remaining=0;
      _clearing=true;
    }
    final epoch=_epoch;
    final result=_tail.then((_) async=>_scan(await _folder(),clear:clear));
    _tail=result.then<void>((_) {},onError:(Object _) {});
    try {return await result;}
    finally {if (clear && epoch==_epoch) _clearing=false;}
  }
}
