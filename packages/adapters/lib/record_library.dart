part of 'recordings.dart';

typedef _ClipStamp=({File file,int bytes,DateTime modified});
typedef _OlderSource=({OlderClip display,_ClipStamp media,_ClipStamp? xml,String token,
    String host,String group,String extension,String order,DateTime recorded});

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

// Old capture fragments and loose finished transport streams both end in
// .ts. Exclude known work-in-progress names first. Sample packet boundaries
// at both ends without reading a whole recording into memory.
Future<bool> _standaloneTs(_ClipStamp source) async {
  if (source.bytes<3*188) return false;
  final handle=await source.file.open();
  try {
    final head=await handle.read(3*204);
    final sync=_TsProgram.layout(head);
    if (source.bytes<3*sync.stride || source.bytes%sync.stride!=0) return false;
    await handle.setPosition(source.bytes-3*sync.stride);
    final tail=await handle.read(3*sync.stride);
    if (tail.length!=3*sync.stride) return false;
    for (final block in [head,tail]) {
      for (var n=0;n<3;n++) {
        final at=sync.offset+n*sync.stride;
        if (at+188>block.length || block[at]!=0x47 || (block[at+3]&0x30)==0) return false;
      }
    }
    return true;
  } on FormatException {
    return false;
  } finally {
    await handle.close();
  }
}

Future<_ClipStamp?> _stamp(File file,{bool transcript=false}) async {
  if (await FileSystemEntity.type(file.path,followLinks:false)!=FileSystemEntityType.file ||
      await file.resolveSymbolicLinks()!=_archivePath(file)) return null;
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

  static final _media=RegExp(r'^(.+)\.(mp4|flv|ts|mkv|webm|mp3|m4a|aac)$',caseSensitive:false);
  static final _attempt=RegExp(r'^(.*?)(?:_\d{6,}(?:\.clock-v1)?\.ts|\.clock-v1\.csv|'
      r'\.(?:mp4|flv|ts|mkv|webm|aac|m4a|mp3)\.(?:part|partial))$',caseSensitive:false);
  static final _date=RegExp(r'^\d{4}-\d{2}-\d{2}$');
  static final _time=RegExp(r'^\d{2}-\d{2}-\d{2}(?:-\d+)?$');
  static String _name(FileSystemEntity f)=>f.uri.pathSegments.where((p)=>p.isNotEmpty).lastOrNull??'';
  static String _base(String name)=>name.replaceFirst(RegExp(r'-\d+$'),'');
  // Container IDs may change during an iOS update. Only normalize identity
  // hashes of the app's legacy recordings, never paths used for access.
  static final _iosDocuments=RegExp(
    r'^/(?:private/)?var/mobile/Containers/Data/Application/'
    r'[a-fA-F0-9]{8}(?:-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}/Documents/PURE_LIVE/RECORDS(?=/|$)');
  static String _identity(String path)=>Platform.isIOS
      ?path.replaceFirst(_iosDocuments,'ios:Documents/PURE_LIVE/RECORDS'):_key(path);

  static String _key(String path)=>Platform.isWindows?path.replaceAll('/','\\').toLowerCase():path;

  static String checkedOrder(Object? raw) {
    if (raw is! String || raw.isEmpty || raw.length>400 ||
        RegExp(r'[\\\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]').hasMatch(raw)) return '';
    final parts=raw.split('/');
    final leaf=parts.removeLast();
    if (leaf.startsWith('.') || !_media.hasMatch(leaf)) return '';
    if (parts.isNotEmpty && _date.hasMatch(parts.first)) parts.removeAt(0);
    if (parts.isNotEmpty && _time.hasMatch(parts.first)) parts.removeAt(0);
    return parts.isEmpty?raw:'';
  }

  static DateTime? _recordedAt(String date,String time) {
    if (!_date.hasMatch(date) || !_time.hasMatch(time)) return null;
    final values=[...date.split('-'),...time.split('-').take(3)].map(int.parse).toList();
    final [y,m,d,h,min,sec]=values;
    if (y<1971 || y>2999) return null;
    final result=DateTime(y,m,d,h,min,sec);
    if (result.year!=y || result.month!=m || result.day!=d || result.hour!=h ||
        result.minute!=min || result.second!=sec) return null;
    return result;
  }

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
    var segmented=false;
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
        final lower=name.toLowerCase();
        if (lower.endsWith('.m3u8') || lower.endsWith('.m3u')) segmented=true;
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
    final time=_time.hasMatch(_name(room))?_name(room):'';
    if (time.isNotEmpty) room=room.parent;
    final date=_date.hasMatch(_name(room))?_name(room):'';
    if (date.isNotEmpty) room=room.parent;
    final recorded=_recordedAt(date,time);
    final host=_name(room);
    final group=_clipHash(_identity(room.path));
    for (final file in files) {
      if (cancelled()) return;
      if (found.length>=2000) {remaining=true;return;}
      final name=_name(file);
      final match=_media.firstMatch(name)!;
      final stem=match[1]!;
      final extension=match[2]!.toLowerCase();
      if (blocked.contains(_base(stem)) || extension=='ts' &&
          (segmented || stem.toLowerCase().endsWith('.clock-v1'))) {skipped++;continue;}
      try {
        final source=await _stamp(file);
        if (source==null || extension=='ts' && !await _standaloneTs(source)) {skipped++;continue;}
        final token=_clipHash(jsonEncode([_identity(file.path),source.bytes,source.modified.microsecondsSinceEpoch]));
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
            room==dir?stem:host,group:group,extension:extension,
            recorded:recorded??source.modified,order:checkedOrder([
              if (date.isNotEmpty) date,if (time.isNotEmpty) time,name,
            ].join('/'))));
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
    scan.found.sort((a,b) {
      final date=b.recorded.compareTo(a.recorded);
      return date!=0?date:a.order.compareTo(b.order);
    });
    final destination=_folders.current.path;
    // Neon indexed bookmarks by the exact string of the old absolute path.
    // Never guess from the basename or coerce paths across operating systems.
    final positionKeys=<String,int>{};
    final ambiguous=<String>{};
    for (final (index,item) in scan.found.indexed) {
      final path=item.media.file.absolute.path;
      final key='recording.position.'+path.hashCode.toUnsigned(32).toString();
      if (positionKeys.containsKey(key)) ambiguous.add(key);
      positionKeys[key]=index;
    }
    for (final key in ambiguous) { positionKeys.remove(key); }
    final eligible=positionKeys.values.toSet();
    var running=false;
    Future<ClipImportResult> apply(Set<int> selection,ClipImportProgress progress,
        bool Function() stopping,Map<int,int> positions) async {
      if (_importing || running || destination!=_folders.current.path) {
        throw const Failure(Problem.unavailable,'录制目录或任务已变化，请重新预览');
      }
      final choices=selection.toList()..sort();
      if (choices.any((i)=>i<0 || i>=scan.found.length) ||
          positions.entries.any((entry)=>!eligible.contains(entry.key) ||
              !selection.contains(entry.key) || entry.value<5000 ||
              ReplayParts.milliseconds(entry.value)==null)) {
        throw const Failure(Problem.malformed,'请重新选择要导入的录制');
      }
      running=true;
      _importing=true;
      int copied=0,skipped=0,failed=0,transferred=0,resumed=0,missed=0;
      bool interrupted=false;
      try {
        final contents=await _list(recover:false);
        final existing={for (final clip in contents) ?clip.importIdentity};
        final store=settings;
        final guarded=store!=null && store.preference('enableCacheLimit')==true &&
            store.preference('recordCleanupConsent')==destination;
        if (guarded) {
          final maximum=preferenceRules['maxCacheMB']!.normalize(store.preference('maxCacheMB')) as int;
          final accounted=<String>{};
          var used=0;
          for (final clip in contents) {
            final take=clip.id.split('.').first;
            if (!inFolder(take,destination)) continue;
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
              final id=await _copyTake(item,stop,(n){
                transferred+=n;
                if (timer.elapsedMilliseconds>=160) {
                  timer.reset();
                  progress(copied+skipped+failed,choices.length,transferred);
                }
              });
              existing.add(item.token);
              copied++;
              final ms=positions[i];
              if (ms!=null) {
                // Publish only after the media directory has been renamed.
                // A competing local viewer's bookmark always wins, even zero.
                final key=CapturedFile.positionKey(id);
                var written=false;
                try {
                  written=store!=null && replacePreferenceGroup(store,{key:null},{key:ms});
                } catch (_) {
                  // A preference failure must not undo a completed copy.
                }
                if (written) {resumed++;} else {missed++;}
              }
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
        return (copied:copied,failed:failed,skipped:skipped,cancelled:interrupted,
            positions:resumed,missedPositions:missed);
      } finally {
        _importing=false;
        running=false;
      }
    }
    return RecordingSelection(scan.found.map((e)=>e.display),scan.skipped,scan.remaining,
        destination,apply,positionKeys:positionKeys);
  }

  Future<String> _copyTake(_OlderSource source,bool Function() stop,void Function(int) report) async {
    void guard() {
      if (stop()) throw const _ImportStopped();
    }
    guard();
    final key=allocateKey();
    final room=Room(RoomId('legacy',source.group),name:source.host,title:source.display.label);
    final target=await _folders.destination(key,room,recorded:source.recorded);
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
      if (source.extension=='ts' && (!await _sameClip(source.media) || !await _standaloneTs(source.media))) {
        throw const Failure(Problem.unavailable,'原文件已变化');
      }
      await transfer(source.media,source.extension);
      final text=source.xml;
      if (text!=null) await transfer(text,'xml');
      final metadata=await reserve('json');
      await metadata.writeAsString(jsonEncode({
        'id':key,'key':room.id.key,'host':room.name,'archive':'astra-1',
        'origin':source.token,'recorded':source.recorded.millisecondsSinceEpoch,
        if (source.order.isNotEmpty) 'originalOrder':source.order,
        if (const {'m4a','mp3','aac'}.contains(source.extension)) 'probeAudio':true,
        if (text!=null) 'transcript':'legacy-xml',
      }),flush:true);
      if (!await _sameClip(source.media) || text!=null && !await _sameClip(text) ||
          await FileSystemEntity.type(target.path,followLinks:false)!=FileSystemEntityType.notFound ||
          await target.parent.resolveSymbolicLinks()!=_archivePath(target.parent)) {
        throw const Failure(Problem.unavailable,'录制文件或目标目录已变化');
      }
      guard();
      // A single same-volume rename publishes the media, metadata and XML.
      await stage.rename(target.path);
      published=true;
      _folders.register(key,target);
      return key+'.'+source.extension;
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
