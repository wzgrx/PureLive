part of 'recordings.dart';

String _folderLabel(String input,{required bool pinyin}) {
  var label=input.trim();
  if(pinyin) {
    label=getPinyin(label,withTone:false,separator:'').toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_-]'),'_');
  }
  label=String.fromCharCodes(label.runes.take(46))
      .replaceAll(RegExp(r'[\x00-\x1f<>:"/\\|?*\s]+'),'_')
      .replaceAll(RegExp(r'^[_\.]+|[_. ]+$'),'');
  if(label.isEmpty) return 'unknown';
  if(RegExp(r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\.|$)',caseSensitive:false).hasMatch(label)) {
    label='_'+label;
  }
  return label;
}

String _under(Directory parent,String name) {
  final slash=Platform.pathSeparator;
  return parent.path.endsWith(slash)?parent.path+name:parent.path+slash+name;
}

// Windows accepts both separators, while resolveSymbolicLinks always returns
// backslashes. Preserve case, segment boundaries and the no-link check.
String _archivePath(FileSystemEntity entry) {
  final path=entry.absolute.path;
  return Platform.isWindows ? path.replaceAll('/', r'\') : path;
}
String _two(int v)=>v.toString().padLeft(2,'0');

/// The archive keeps older roots discoverable without copying a user's files.
/// A picked directory is only a parent. Its unrelated contents are never indexed.
class _ArchiveFolders {
  // Use one root spelling for allocation, receipts and directory scans.
  // Taking the marker's parent strips trailing separators, preserving '/' and drive roots.
  _ArchiveFolders(Directory folder,this.store,this.picker)
      :fallback=File(_under(Directory(_archivePath(folder)),marker)).parent;
  final Directory fallback;
  final Library? store;
  final Future<Directory?> Function()? picker;
  final paths=<String,Directory>{};
  final roots=<String,String>{};
  void register(String id,Directory target) {
    paths[id]=target;
    roots[id]=target.parent.parent.parent.parent.path;
  }
  static const marker='.purelive-recordings-v1';

  List<String> get _previous {
    final saved=store?.preference('recordLibraries');
    return picker!=null && saved is List?saved.whereType<String>().toList():[];
  }
  Directory get current {
    final chosen=store?.preference('recordSavePath');
    if(picker!=null && chosen is String && chosen.isNotEmpty && _previous.contains(chosen)) {
      return Directory(chosen);
    }
    return fallback;
  }

  Future<bool> select({required bool reset}) async {
    final library=store;
    if (library==null) return false;
    final expected=<String,Object?>{for (final key in const [
      'recordSavePath','recordLibraries','recordCleanupConsent','enableCacheLimit',
    ]) key:library.preference(key)};
    final old=current.path;
    final previous=_previous;
    bool commit(String path) {
      final changed=old!=(path.isEmpty?fallback.path:path);
      final ok=replacePreferenceGroup(library,expected,{
        'recordSavePath':path,
        if (path.isNotEmpty) 'recordLibraries':{...previous,path}.toList(),
        if (changed)...{'recordCleanupConsent':null,'enableCacheLimit':false},
      });
      if (!ok) throw const Failure(Problem.unavailable,'录制设置已变更，请重新选择目录');
      return changed;
    }
    if (reset) return commit('');
    final parent=await picker?.call();
    if (parent==null) return false;
    final path=Directory(await parent.resolveSymbolicLinks());
    final nested=await FileSystemEntity.type(_under(path,marker),followLinks:false);
    final root=nested==FileSystemEntityType.file?path:Directory(_under(path,'PureLive Recordings'));
    if (root.path==fallback.path) return commit('');
    if (await FileSystemEntity.type(root.path,followLinks:false)==FileSystemEntityType.notFound) {
      await root.create();
    }
    if (await FileSystemEntity.type(root.path,followLinks:false)!=FileSystemEntityType.directory ||
        await root.resolveSymbolicLinks()!=root.path) {
      throw const Failure(Problem.unavailable,'请选择实际目录');
    }
    final file=File(_under(root,marker));
    final stamp=await FileSystemEntity.type(file.path,followLinks:false);
    if (stamp==FileSystemEntityType.notFound) {
      if (!await root.list(followLinks:false).isEmpty) {
        throw const Failure(Problem.unavailable,'目标子目录已有其他文件，请换一个位置');
      }
      await file.create(exclusive:true);
    } else if (stamp!=FileSystemEntityType.file) {
      throw const Failure(Problem.unavailable,'录制库标记无效，请另选目录');
    }
    final probe=await root.createTemp('.write-');
    await probe.delete();
    return commit(root.path);
  }

  Future<bool> _hasMarker(Directory dir) async =>
      await FileSystemEntity.type(_under(dir,marker),followLinks:false)==FileSystemEntityType.file;

  Future<void> allocate(String id,Room room) async {
    final target=await destination(id,room);
    if (await FileSystemEntity.type(target.path,followLinks:false)==FileSystemEntityType.notFound) {
      await target.create();
    }
    if (await FileSystemEntity.type(target.path,followLinks:false)!=FileSystemEntityType.directory) {
      throw const Failure(Problem.unsupported,'录制目录发生变化');
    }
    register(id,target);
  }

  Future<Directory> destination(String id,Room room,{DateTime? recorded}) async {
    final now=recorded??DateTime.fromMicrosecondsSinceEpoch(int.parse(id));
    final roman=store?.preference('recorder_folder_naming_strategy')==true;
    var parent=current;
    if(parent.path!=fallback.path && !await _hasMarker(parent)) {
      throw const Failure(Problem.unsupported,'录制目录已移动，请重新选择目录');
    }
    await parent.create(recursive:true);
    if(await FileSystemEntity.type(parent.path,followLinks:false)!=FileSystemEntityType.directory) {
      throw const Failure(Problem.unsupported,'录制目录不可用');
    }
    final root=parent;
    final date=[now.year.toString(),_two(now.month),_two(now.day)].join('-');
    final time=[_two(now.hour),_two(now.minute),_two(now.second),id.substring(id.length-6)].join('-');
    for(final name in [_folderLabel(room.id.source,pinyin:false),
        _folderLabel(room.name,pinyin:roman),date]) {
      parent=Directory(_under(parent,name));
      if(await FileSystemEntity.type(parent.path,followLinks:false)==FileSystemEntityType.notFound) {
        await parent.create();
      }
      if(await FileSystemEntity.type(parent.path,followLinks:false)!=FileSystemEntityType.directory) {
        throw const Failure(Problem.unsupported,'录制目录发生变化');
      }
    }
    // On case-insensitive volumes a renamed host may reuse a directory
    // with the old spelling. Bind tickets to the path the next scan will see.
    final actual=await parent.resolveSymbolicLinks();
    final requested=_archivePath(parent);
    if (actual!=requested) {
      final resolved=Directory(actual);
      if (resolved.parent.parent.parent.path!=_archivePath(root) ||
          actual.toLowerCase()!=requested.toLowerCase() ||
          !await FileSystemEntity.identical(actual,requested)) {
        throw const Failure(Problem.unsupported,'录制目录发生变化');
      }
      parent=resolved;
    }
    return Directory(_under(parent,time));
  }

  /// Discover only original flat Astra clips or exactly four levels of
  /// structured recordings. Skip symlinks, temporary files and unrelated trees.
  Stream<File> scan({String? only}) async* {
    for(final path in {fallback.path,..._previous}) {
      if (only!=null && only!=path) continue;
      final root=Directory(path);
      try {
        if(await FileSystemEntity.type(path,followLinks:false)!=FileSystemEntityType.directory) continue;
        if(path!=fallback.path && !await _hasMarker(root)) continue;
        yield* _walk(root,0,path);
      } on FileSystemException {
        // Unmounted removable media should not hide accessible roots.
      }
    }
  }
  Stream<File> _walk(Directory folder,int depth,String root) async* {
    try {
      await for(final entry in folder.list(followLinks:false)) {
        if(entry is Directory && depth<4) {
          final name=entry.uri.pathSegments.where((part)=>part.isNotEmpty).last;
          if(depth==0 && !RegExp(r'^[a-z0-9_.-]+$').hasMatch(name)) continue;
          if(depth==2 && !RegExp(r'^\d{4}-\d\d-\d\d$').hasMatch(name)) continue;
          if(depth==3 && !RegExp(r'^\d\d-\d\d-\d\d-\d{6}$').hasMatch(name)) continue;
          yield* _walk(entry,depth+1,root);
        } else if(entry is File && (depth==4 || root==fallback.path && depth==0)) {
          final name=entry.uri.pathSegments.last;
          if(!DiskArchive._valid.hasMatch(name)) continue;
          final key=name.split('.').first;
          if(depth==4 && await FileSystemEntity.type(_under(folder,key+'.json'),
              followLinks:false)!=FileSystemEntityType.file) continue;
          if(paths.putIfAbsent(key,()=>folder).path!=folder.path) continue;
          roots[key]=root;
          yield entry;
        }
      }
    } on FileSystemException {return;}
  }
}
