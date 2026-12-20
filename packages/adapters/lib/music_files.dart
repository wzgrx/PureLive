part of 'astra_adapters.dart';

/// A private, replaceable cache. Only finalised media files participate in
/// lookup. No playlist, playback URL or request header is written here.
final class MusicFiles implements SongCache,SongCacheInventory {
  MusicFiles(this.store,this.directory);
  final Library store;
  final Future<Directory> Function() directory;
  final _completed=RegExp(r'^[a-f0-9]{64}\.m4a$');
  final _writing=RegExp(r'^[a-f0-9]{64}\.\d+\.part$');
  int _job=0;
  HttpClient? _active;
  Future<void> _writes=Future.value();
  int get _limit {
    final value=preferenceRules['musicCacheLimitMb']!.normalize(store.preference('musicCacheLimitMb')) as int;
    return value*1024*1024;
  }

  Future<Directory> _folder() async {
    final base=await directory();
    final folder=Directory.fromUri(base.uri.resolve('purelive-astra-audio/'));
    await folder.create(recursive:true);
    if (await FileSystemEntity.isLink(folder.path)) throw const FileSystemException();
    return folder;
  }
  String _hash(String id)=>sha256.convert(utf8.encode(id)).toString();

  bool _audioHeader(List<int> bytes)=>bytes.length>=12 &&
      (String.fromCharCodes(bytes,4,8)=='ftyp' || String.fromCharCodes(bytes,0,4)=='fLaC');

  @override
  Future<Uri?> lookup(String id) async {
    try {
      final max=_limit;
      if (max<=0) return null;
      final folder=await _folder();
      final entry=File.fromUri(folder.uri.resolve(_hash(id)+'.m4a'));
      if (await FileSystemEntity.type(entry.path,followLinks:false)!=FileSystemEntityType.file) return null;
      final size=await entry.length();
      if (size<1024 || size>max) return null;
      final input=await entry.open();
      try {
        if (!_audioHeader(await input.read(12))) return null;
      } finally {
        await input.close();
      }
      await entry.setLastModified(DateTime.now());
      return entry.uri;
    } catch (_) {
      return null;
    }
  }

  @override
  void cancel() {
    _job++;
    _active?.close(force:true);
    _active=null;
  }

  @override
  void keep(String id,Line line,bool Function() current) {
    cancel();
    final ticket=_job;
    _writes=_writes.then((_) async {
      if (ticket!=_job || !current() || !line.audioOnly || _limit<1024) return;
      final url=line.uri;
      if (url.scheme!='https' || url.hasPort || url.hasFragment || url.userInfo.isNotEmpty ||
          !const ['bilivideo.com','bilivideo.cn','hdslb.com'].any((h)=>url.host==h || url.host.endsWith('.'+h))) {
        return;
      }
      final folder=await _folder();
      final name=_hash(id);
      final target=File.fromUri(folder.uri.resolve(name+'.m4a'));
      final temp=File.fromUri(folder.uri.resolve(name+'.'+DateTime.now().microsecondsSinceEpoch.toString()+'.part'));
      if (ticket!=_job || !current()) return;
      final client=routed(store)..connectionTimeout=const Duration(seconds:8);
      _active=client;
      bool valid()=>ticket==_job && current();
      RandomAccessFile? file;
      var created=false;
      try {
        final request=await client.getUrl(url);
        request.followRedirects=false;
        for(final field in line.headers.entries) {
          if (const {'referer','user-agent'}.contains(field.key.toLowerCase())) {
            request.headers.set(field.key,field.value);
          }
        }
        request.headers.set('Accept-Encoding','identity');
        final response=await request.close().timeout(const Duration(seconds:12));
        final expected=response.contentLength;
        if (!valid() || response.statusCode!=200 || expected<1024 ||
            expected>_limit || expected>256*1024*1024) return;
        await temp.create(exclusive:true);
        created=true;
        final output=await temp.open(mode:FileMode.writeOnly);
        file=output;
        var count=0;
        final prefix=<int>[];
        await for(final piece in response.timeout(const Duration(seconds:12))) {
          count+=piece.length;
          if (!valid() || count>expected) return;
          if (prefix.length<12) {
            prefix.addAll(piece.take(12-prefix.length));
            if (prefix.length==12 && !_audioHeader(prefix)) return;
          }
          await output.writeFrom(piece);
        }
        await output.close();
        file=null;
        if (!valid() || count!=expected || count>_limit) return;
        // Only a complete replacement may displace a usable offline track.
        // The old target, if present, is replaced by rename, not counted twice.
        final retained=await _prune(folder,_limit-expected,replacing:target.uri,current:valid);
        if (!valid() || retained+expected>_limit) return;
        await temp.rename(target.path);
        created=false;
      } finally {
        client.close(force:true);
        if (identical(_active,client)) _active=null;
        try { await file?.close(); } catch (_) {}
        if (created) { try { await temp.delete(); } catch (_) {} }
      }
    }).catchError((Object _){});
  }

  @override
  Future<({int files,int bytes})> usage() async {
    final folder=await _folder();
    var files=0,bytes=0;
    await for (final entry in folder.list(followLinks:false)) {
      if (entry is! File || !_completed.hasMatch(entry.uri.pathSegments.last)) continue;
      final stat=await entry.stat();
      if (stat.type!=FileSystemEntityType.file) continue;
      files++;
      bytes+=stat.size;
    }
    return (files:files,bytes:bytes);
  }

  @override
  Future<int> trim({bool clear=false})=>_trim(clear:clear);

  @override
  Future<int> trimKeeping(Uri? Function() active)=>_trim(active:active);

  Future<int> _trim({bool clear=false,Uri? Function()? active}) {
    cancel();
    final result=_writes.then((_) async=>_prune(await _folder(),clear?0:_limit,active:active));
    _writes=result.then<void>((_) {},onError:(Object _) {});
    return result;
  }

  Future<int> _prune(Directory folder,int limit,
      {Uri? replacing,Uri? Function()? active,bool Function()? current}) async {
    final items=<(File,FileStat)>[];
    var bytes=0;
    await for(final entry in folder.list(followLinks:false)) {
      if (entry is! File) continue;
      final name=entry.uri.pathSegments.last;
      if (_writing.hasMatch(name)) {
        final modified=await entry.lastModified();
        if (DateTime.now().difference(modified).inHours>12) {
          try {await entry.delete();} catch (_) {}
        }
      }
      if (!_completed.hasMatch(name) || entry.uri==replacing) continue;
      final stat=await entry.stat();
      if (stat.type!=FileSystemEntityType.file) continue;
      items.add((entry,stat));
      bytes+=stat.size;
    }
    items.sort((a,b)=>a.$2.modified.compareTo(b.$2.modified));
    for(final (file,stat) in items) {
      if (bytes<=limit || current?.call()==false) break;
      if (file.uri==active?.call()) continue;
      try { await file.delete();bytes-=stat.size; } catch (_) {}
    }
    return bytes;
  }
}
