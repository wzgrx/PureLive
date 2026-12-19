part of 'recordings.dart';

typedef _ClipStamp=({File file,int bytes,DateTime modified});
typedef _OlderSource=({OlderClip display,_ClipStamp media,_ClipStamp? xml,String token,
    String host,String group,String extension});

String _clipHash(String value)=>sha256.convert(utf8.encode(value)).toString();

/// Only complete companion documents are eligible for copying. Never parse
/// untrusted XML entities, linked resources or an entire multi-GB chat file.
Future<bool> _oldXml(RandomAccessFile handle,int length) async {
  if (length<7) return false;
  final n=length.clamp(0,1024);
  final first=utf8.decode(await handle.read(n),allowMalformed:true).trimLeft();
  if (!RegExp(r'^(?:<\?xml\b[^?]*\?>\s*)?<i(?:\s[^>]*)?>').hasMatch(first)) return false;
  await handle.setPosition(length-n);
  final last=utf8.decode(await handle.read(n),allowMalformed:true);
  return last.trimRight().endsWith('</i>');
}

Future<_ClipStamp?> _stamp(File file,{bool transcript=false}) async {
  if (await FileSystemEntity.type(file.path,followLinks:false)!=FileSystemEntityType.file ||
      await file.resolveSymbolicLinks()!=file.absolute.path) return null;
  final stat=await file.stat();
  if (stat.size<=0 || stat.type!=FileSystemEntityType.file) return null;
  if (transcript) {
    final handle=await file.open();
    try {
      if (!await _oldXml(handle,stat.size)) return null;
    } finally {
      await handle.close();
    }
  }
  return (file:file,bytes:stat.size,modified:stat.modified);
}

Future<bool> _sameClip(_ClipStamp entry) async {
  final now=await _stamp(entry.file);
  return now!=null && now.bytes==entry.bytes && now.modified==entry.modified;
}

/// A temporary, bounded discovery session. Nothing in an older library is
/// renamed, deleted, opened for writing, or made a retention candidate.
final class _OlderClips {
  _OlderClips(this.archive,this.known,this.cancelled);
  final DiskArchive archive;
  final Set<String> known;
  final bool Function() cancelled;
  final found=<_OlderSource>[];
  final _visited=<String>{};
  int skipped=0,_visitedFiles=0;
  bool remaining=false;

  static final _media=RegExp(r'^(.+)\.(mp4|flv|mkv|webm|mp3|m4a|aac)$',caseSensitive:false);
  static final _attempt=RegExp(r'^(.*?)(?:_\d{6,}(?:\.clock-v1)?\.ts|\.clock-v1\.csv|'
      r'\.(?:mp4|flv|mkv|webm|aac|m4a|mp3)\.(?:part|partial))$',caseSensitive:false);
  static final _date=RegExp(r'^\d{4}-\d{2}-\d{2}$');
  static final _time=RegExp(r'^\d{2}-\d{2}-\d{2}(?:-\d+)?$');
  static String _name(FileSystemEntity f)=>f.uri.pathSegments.where((p)=>p.isNotEmpty).lastOrNull??'';
  static String _base(String name)=>name.replaceFirst(RegExp(r'-\d+$'),'');
  static String _key(String path)=>Platform.isWindows?path.replaceAll('/','\\').toLowerCase():path;

  Future<void> scan(Directory root) async {
    if (cancelled() || remaining) return;
    try {
      if (await FileSystemEntity.type(root.path,followLinks:false)!=FileSystemEntityType.directory) return;
      final path=await root.resolveSymbolicLinks();
      final selected=Directory(path);
      // A user can also choose a subfolder inside a current Astra library.
      var parent=selected;
      while (true) {
        if (_key(parent.path)==_key(archive.folder.absolute.path) ||
            await archive._folders._hasMarker(parent)) return;
        final up=parent.parent;
        if (up.path==parent.path) break;
        parent=up;
      }
      await _walk(selected,_name(selected),0);
    } on FileSystemException {
      skipped++;
    }
  }

  Future<void> _walk(Directory dir,String relative,int depth) async {
    if (cancelled() || remaining || !_visited.add(_key(dir.path))) return;
    if (depth>10) {skipped++;return;}
    if (_visited.length>16000) {remaining=true;return;}
    final folders=<Directory>[],files=<File>[];
    final blocked=<String>{};
    final text=<String,File>{};
    try {
      if (await archive._folders._hasMarker(dir) ||
          _key(dir.path)==_key(archive.folder.absolute.path)) return;
      await for (final entry in dir.list(followLinks:false)) {
        if (cancelled()) return;
        if (++_visitedFiles>120000) {remaining=true;return;}
        final name=_name(entry);
        if (name.isEmpty || name.startsWith('.')) continue;
        if (entry is Directory) {folders.add(entry);continue;}
        if (entry is! File) continue;
        final prefix=_attempt.firstMatch(name)?[1];
        if (prefix!=null) {
          blocked.add(_base(prefix));
        } else if (name.toLowerCase().endsWith('.xml')) {
          text[name.substring(0,name.length-4)]=entry;
        } else if (_media.hasMatch(name)) {
          files.add(entry);
        }
      }
    } on FileSystemException {
      skipped++;
      return;
    }
    var room=dir;
    if (_time.hasMatch(_name(room))) room=room.parent;
    if (_date.hasMatch(_name(room))) room=room.parent;
    final host=_name(room);
    final group=_clipHash(_key(room.path));
    for (final file in files) {
      if (cancelled()) return;
      if (found.length>=2000) {remaining=true;return;}
      final name=_name(file);
      final match=_media.firstMatch(name)!;
      final stem=match[1]!;
      if (blocked.contains(_base(stem))) {skipped++;continue;}
      try {
        final source=await _stamp(file);
        if (source==null) {skipped++;continue;}
        final token=_clipHash(jsonEncode([_key(file.path),source.bytes,source.modified.microsecondsSinceEpoch]));
        if (!known.add(token)) {skipped++;continue;}
        final side=text[stem];
        _ClipStamp? transcript;
        if (side!=null) {
          try {transcript=await _stamp(side,transcript:true);} on FileSystemException {}
          if (transcript==null) skipped++;
        }
        final display=(label:name,location:relative,modified:source.modified,
            bytes:source.bytes+(transcript?.bytes??0),transcript:transcript!=null);
        found.add((display:display,media:source,xml:transcript,token:token,host:
            room==dir?stem:host,group:group,extension:match[2]!.toLowerCase()));
      } on FileSystemException {skipped++;}
    }
    for (final folder in folders) {
      if (cancelled() || remaining) break;
      await _walk(folder,relative+'/'+_name(folder),depth+1);
    }
  }
}

final class _ImportStopped implements Exception {
  const _ImportStopped();
}

extension _OlderLibrary on DiskArchive {
  Future<Set<String>> _copied() async => {
    for (final f in await _list(recover:false)) ?f.importIdentity,
  };

  Future<RecordingSelection?> _planOlder(bool browse,bool Function() cancelled) async {
    final places=await findOlder?.call(browse);
    if (places==null || cancelled()) return null;
    final scan=_OlderClips(this,await _copied(),cancelled);
    for (final dir in places) {
      await scan.scan(dir);
      if (cancelled()) return null;
    }
    scan.found.sort((a,b)=>b.media.modified.compareTo(a.media.modified));
    final destination=_folders.current.path;
    var running=false;
    Future<ClipImportResult> apply(Set<int> selection,ClipImportProgress progress,bool Function() stopping) async {
      if (_importing || running || destination!=_folders.current.path) {
        throw const Failure(Problem.unavailable,'录制目录或任务已变化，请重新预览');
      }
      final choices=selection.toList()..sort();
      if (choices.any((i)=>i<0 || i>=scan.found.length)) {
        throw const Failure(Problem.malformed,'请重新选择要导入的录制');
      }
      running=true;
      _importing=true;
      int copied=0,skipped=0,failed=0,transferred=0;
      bool interrupted=false;
      try {
        final contents=await _list(recover:false);
        final existing={for (final clip in contents) ?clip.importIdentity};
        final store=settings;
        final guarded=store!=null && store.preference('enableCacheLimit')==true &&
            store.preference('recordCleanupConsent')==destination;
        if (guarded && store!=null) {
          final maximum=preferenceRules['maxCacheMB']!.normalize(store.preference('maxCacheMB')) as int;
          final prefix=Directory(destination).absolute.path+Platform.pathSeparator;
          final accounted=<String>{};
          var used=0;
          for (final clip in contents) {
            final take=clip.id.split('.').first;
            if (_folders.paths[take]?.absolute.path.startsWith(prefix)!=true) continue;
            used+=clip.size;
            if (accounted.add(take)) used+=clip.transcript?.bytes??0;
          }
          for (final i in choices) {
            final item=scan.found[i];
            if (!existing.contains(item.token)) used+=item.display.bytes;
          }
          if (used>maximum*1024*1024) {
            throw const Failure(Problem.unavailable,'导入后将超过自动清理上限，请减少选择或先调整录制容量');
          }
        }
        final timer=Stopwatch()..start();
        bool stop()=>stopping() || _folders.current.path!=destination;
        for (final i in choices) {
          if (stop()) {interrupted=true;break;}
          final item=scan.found[i];
          if (existing.contains(item.token)) {
            skipped++;
          } else {
            final before=transferred;
            try {
              await _copyTake(item,stop,(n){
                transferred+=n;
                if (timer.elapsedMilliseconds>=160) {
                  timer.reset();
                  progress(copied+skipped+failed,choices.length,transferred);
                }
              });
              existing.add(item.token);
              copied++;
            } on _ImportStopped {
              interrupted=true;
              break;
            } on FileSystemException {
              transferred=before;
              failed++;
            } on Failure {
              transferred=before;
              failed++;
            }
          }
          progress(copied+skipped+failed,choices.length,transferred);
        }
        return (copied:copied,failed:failed,skipped:skipped,cancelled:interrupted);
      } finally {
        _importing=false;
        running=false;
      }
    }
    return RecordingSelection(scan.found.map((e)=>e.display),scan.skipped,scan.remaining,destination,apply);
  }

  Future<void> _copyTake(_OlderSource source,bool Function() stop,void Function(int) report) async {
    void guard() {
      if (stop()) throw const _ImportStopped();
    }
    guard();
    final key=allocateKey();
    final room=Room(RoomId('legacy',source.group),name:source.host,title:source.display.label);
    final target=await _folders.destination(key,room,recorded:source.media.modified);
    guard();
    final stage=await target.parent.createTemp('.import-');
    final owned=<File>[];
    var published=false;
    _active.add(key);
    Future<File> reserve(String extension) async {
      final f=File(_under(stage,key+'.'+extension));
      await f.create(exclusive:true);
      owned.add(f);
      return f;
    }
    Future<void> transfer(_ClipStamp input,String extension) async {
      guard();
      if (!await _sameClip(input)) throw const Failure(Problem.unavailable,'原文件已变化');
      final staged=await reserve(extension);
      final sink=await staged.open(mode:FileMode.write);
      try {
        // Do not follow a growing file past the selected byte count.
        await for (final buffer in input.file.openRead(0,input.bytes)) {
          guard();
          await sink.writeFrom(buffer);
          report(buffer.length);
        }
        await sink.flush();
      } finally {await sink.close();}
      if (await staged.length()!=input.bytes || !await _sameClip(input)) {
        throw const Failure(Problem.unavailable,'旧录制在复制时发生变化');
      }
    }

    try {
      await transfer(source.media,source.extension);
      final text=source.xml;
      if (text!=null) await transfer(text,'xml');
      final metadata=await reserve('json');
      await metadata.writeAsString(jsonEncode({
        'id':key,'key':room.id.key,'host':room.name,'archive':'astra-1',
        'origin':source.token,'recorded':source.media.modified.millisecondsSinceEpoch,
        if (const {'m4a','mp3','aac'}.contains(source.extension)) 'probeAudio':true,
        if (text!=null) 'transcript':'legacy-xml',
      }),flush:true);
      if (!await _sameClip(source.media) || text!=null && !await _sameClip(text) ||
          await FileSystemEntity.type(target.path,followLinks:false)!=FileSystemEntityType.notFound ||
          await target.parent.resolveSymbolicLinks()!=target.parent.absolute.path) {
        throw const Failure(Problem.unavailable,'录制文件或目标目录已变化');
      }
      guard();
      // A single same-volume rename publishes the media, metadata and XML.
      await stage.rename(target.path);
      published=true;
      _folders.paths[key]=target;
    } finally {
      _active.remove(key);
      if (!published) {
        for (final f in owned) {
          try {await f.delete();} on FileSystemException {}
        }
        try {await stage.delete();} on FileSystemException {}
      }
    }
  }
}
