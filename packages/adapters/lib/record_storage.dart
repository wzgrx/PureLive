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

String _under(Directory parent,String name)=>parent.path+Platform.pathSeparator+name;
String _two(int v)=>v.toString().padLeft(2,'0');

/// The archive keeps older roots discoverable without copying a user's files.
/// A picked directory is only a parent. Its unrelated contents are never indexed.
class _ArchiveFolders {
  _ArchiveFolders(this.fallback,this.store,this.picker);
  final Directory fallback;
  final Library? store;
  final Future<Directory?> Function()? picker;
  final paths=<String,Directory>{};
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
    if(reset) {
      store?.setPreference('recordSavePath','');
      return true;
    }
    final parent=await picker?.call();
    if(parent==null) return false;
    final path=Directory(await parent.resolveSymbolicLinks());
    final nested=File(_under(path,marker));
    final root=await nested.exists()?path:Directory(_under(path,'PureLive Recordings'));
    if(root.path==fallback.path) return select(reset:true);
    await root.create(recursive:true);
    if(await FileSystemEntity.type(root.path,followLinks:false)!=FileSystemEntityType.directory) {
      throw const Failure(Problem.unavailable,'请选择实际目录');
    }
    final file=File(_under(root,marker));
    if(!await file.exists()) {
      if(!await root.list(followLinks:false).isEmpty) {
        throw const Failure(Problem.unavailable,'目标子目录已有其他文件，请换一个位置');
      }
      await file.create(exclusive:true);
    }
    final probe=await root.createTemp('.write-');
    await probe.delete();
    store?.setPreference('recordLibraries',{..._previous,root.path}.toList());
    store?.setPreference('recordSavePath',root.path);
    return true;
  }

  Future<void> allocate(String id,Room room) async {
    final now=DateTime.fromMicrosecondsSinceEpoch(int.parse(id));
    final roman=store?.preference('recorder_folder_naming_strategy')==true;
    var parent=current;
    if(parent.path!=fallback.path && !await File(_under(parent,marker)).exists()) {
      throw const Failure(Problem.unsupported,'录制目录已移动，请重新选择目录');
    }
    await parent.create(recursive:true);
    if(await FileSystemEntity.type(parent.path,followLinks:false)!=FileSystemEntityType.directory) {
      throw const Failure(Problem.unsupported,'录制目录不可用');
    }
    final date=[now.year.toString(),_two(now.month),_two(now.day)].join('-');
    final time=[_two(now.hour),_two(now.minute),_two(now.second),id.substring(id.length-6)].join('-');
    for(final name in [_folderLabel(room.id.source,pinyin:false),
        _folderLabel(room.name,pinyin:roman),date,time]) {
      parent=Directory(_under(parent,name));
      if(await FileSystemEntity.type(parent.path,followLinks:false)==FileSystemEntityType.notFound) {
        await parent.create();
      }
      if(await FileSystemEntity.type(parent.path,followLinks:false)!=FileSystemEntityType.directory) {
        throw const Failure(Problem.unsupported,'录制目录发生变化');
      }
    }
    paths[id]=parent;
  }

  /// Discover only original flat Astra clips or exactly four levels of
  /// structured recordings. Skip symlinks, temporary files and unrelated trees.
  Stream<File> scan() async* {
    for(final path in {fallback.path,..._previous}) {
      final root=Directory(path);
      try {
        if(await FileSystemEntity.type(path,followLinks:false)!=FileSystemEntityType.directory) continue;
        if(path!=fallback.path && !await File(_under(root,marker)).exists()) continue;
        yield* _walk(root,0,path==fallback.path);
      } on FileSystemException {
        // Unmounted removable media should not hide accessible roots.
      }
    }
  }
  Stream<File> _walk(Directory folder,int depth,bool local) async* {
    try {
      await for(final entry in folder.list(followLinks:false)) {
        if(entry is Directory && depth<4) {
          final name=entry.uri.pathSegments.where((part)=>part.isNotEmpty).last;
          if(depth==0 && !RegExp(r'^[a-z0-9_.-]+$').hasMatch(name)) continue;
          if(depth==2 && !RegExp(r'^\d{4}-\d\d-\d\d$').hasMatch(name)) continue;
          if(depth==3 && !RegExp(r'^\d\d-\d\d-\d\d-\d{6}$').hasMatch(name)) continue;
          yield* _walk(entry,depth+1,local);
        } else if(entry is File && (depth==4 || local && depth==0)) {
          final name=entry.uri.pathSegments.last;
          if(!DiskArchive._valid.hasMatch(name)) continue;
          final key=name.split('.').first;
          if(depth==4 && await FileSystemEntity.type(_under(folder,key+'.json'),
              followLinks:false)!=FileSystemEntityType.file) continue;
          if(paths.putIfAbsent(key,()=>folder).path==folder.path) yield entry;
        }
      }
    } on FileSystemException {return;}
  }
}
