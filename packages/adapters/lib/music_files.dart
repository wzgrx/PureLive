part of 'astra_adapters.dart';

/// A private, replaceable cache. Only finalised media files participate in
/// lookup. No playlist, playback URL or request header is written here.
final class MusicFiles implements SongCache {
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
        final free=await _prune(folder,_limit-expected);
        if (!valid() || free+expected>_limit) return;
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
            if (prefix.length==12 && String.fromCharCodes(prefix,4,8)!='ftyp' &&
                String.fromCharCodes(prefix,0,4)!='fLaC') return;
          }
          await output.writeFrom(piece);
        }
        await output.close();
        file=null;
        if (!valid() || count!=expected || count>_limit) return;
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
  Future<int> trim({bool clear=false}) {
    cancel();
    final result=_writes.then((_) async=>_prune(await _folder(),clear?0:_limit));
    _writes=result.then<void>((_) {},onError:(Object _) {});
    return result;
  }

  Future<int> _prune(Directory folder,int limit) async {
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
      if (!_completed.hasMatch(name)) continue;
      final stat=await entry.stat();
      if (stat.type!=FileSystemEntityType.file) continue;
      items.add((entry,stat));
      bytes+=stat.size;
    }
    items.sort((a,b)=>a.$2.modified.compareTo(b.$2.modified));
    for(final (file,stat) in items) {
      if (bytes<=limit) break;
      try { await file.delete();bytes-=stat.size; } catch (_) {}
    }
    return bytes;
  }
}
