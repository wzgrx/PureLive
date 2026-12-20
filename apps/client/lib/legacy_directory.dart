part of 'main.dart';

/// Names used by the desktop store and the older settings and IPTV import.
/// The directory picker is the only source of a root. Never enumerate the
/// user's other installations, follow a link or retain a chosen directory.
final class _PriorFile {
  const _PriorFile(this.root,this.relative,this.stamp);
  final Directory root;
  final String relative;
  final ({int bytes,DateTime modified,DateTime changed}) stamp;
  File get file=>File.fromUri(root.uri.resolve(relative));
  bool get settings=>relative.endsWith('.hive');
  String get format=>settings?'3.x · Hive':relative.endsWith('pure_live_tv.db')
      ?'3.x · IPTV':'Pure Live · SQLite';

  static Iterable<String> get _paths sync* {
    yield 'pure_live.db';
    yield 'UserData/pure_live.db';
    for (final base in const ['','AppData/','PURE_LIVE/','pure_live/']) {
      yield base+'app_settings.hive';
      yield base+'HIVE_DB/app_settings.hive';
      yield base+'pure_live_tv.db';
      yield base+'pure_live_tv/pure_live_tv.db';
      yield base+'IPTV_CACHE/pure_live_tv/pure_live_tv.db';
    }
  }

  static Future<_PriorFile?> _inspect(Directory root,String relative) async {
    var uri=root.uri;
    final segments=relative.split('/');
    for (final folder in segments.take(segments.length-1)) {
      uri=uri.resolve(folder+'/');
      final path=Directory.fromUri(uri).path;
      if (await FileSystemEntity.type(path,followLinks:false)!=FileSystemEntityType.directory) return null;
    }
    final candidate=File.fromUri(uri.resolve(segments.last));
    if (await FileSystemEntity.type(candidate.path,followLinks:false)!=FileSystemEntityType.file) return null;
    final stat=await candidate.stat();
    if (stat.type!=FileSystemEntityType.file) return null;
    return _PriorFile(root,relative,(bytes:stat.size,modified:stat.modified,changed:stat.changed));
  }

  static Future<List<_PriorFile>> find(Directory root) async {
    final found=<_PriorFile>[];
    for (final path in _paths) {
      try {
        final entry=await _inspect(root,path);
        if (entry==null) continue;
        var duplicate=false;
        for (final other in found) {
          if (await FileSystemEntity.identical(other.file.path,entry.file.path)) {
            duplicate=true;
            break;
          }
        }
        if (!duplicate) found.add(entry);
      } on FileSystemException {
        // One unavailable subfolder must not hide other usable sources.
      }
    }
    return found;
  }

  // Guard the read on both sides. After that the preview and the import
  // share a detached plan and never reopen the original files.
  Future<bool> unchanged() async {
    try {
      if (await FileSystemEntity.type(root.path,followLinks:false)!=FileSystemEntityType.directory ||
          (await _inspect(root,relative))?.stamp!=stamp) return false;
      if (!settings) {
        for (final suffix in const ['-wal','-journal','-shm']) {
          final sidecar=File(file.path+suffix);
          final type=await FileSystemEntity.type(sidecar.path,followLinks:false);
          if (type==FileSystemEntityType.notFound) continue;
          if (type!=FileSystemEntityType.file) return false;
          if (suffix!='-shm' && await sidecar.length()>0) return false;
        }
      }
      return true;
    } on FileSystemException {
      return false;
    }
  }
}

extension _LocalMigration on Host {
  Future<void> _openLegacyDirectory(BuildContext context) async {
    final folder=await FilePicker.pickDirectory(dialogTitle:ClientWords.of(context,'选择旧版资料目录'));
    if (folder==null || !context.mounted) return;
    if (folder.scheme!='file' || folder.path.isEmpty) {
      notice(context,ClientWords.of(context,'未找到旧版资料。也可直接选择数据库或 Hive 文件。'));
      return;
    }
    final source=Directory.fromUri(folder);
    if (!source.isAbsolute) throw const FormatException('目录无效');
    final root=Directory(await source.resolveSymbolicLinks());
    final candidates=await _PriorFile.find(root);
    if (!context.mounted || ModalRoute.isCurrentOf(context)==false) return;
    if (candidates.isEmpty) {
      notice(context,ClientWords.of(context,'未找到旧版资料。也可直接选择数据库或 Hive 文件。'));
      return;
    }
    final selected=await showDialog<_PriorFile>(context:context,builder:(ctx)=>AlertDialog(
      scrollable:true,title:const AstraText('选择旧版资料目录'),
      content:SizedBox(width:520,child:Column(mainAxisSize:MainAxisSize.min,
          crossAxisAlignment:CrossAxisAlignment.start,children:[
        const AstraText('请先关闭旧客户端。一次只预览一份文件，确认后才导入。'),
        const SizedBox(height:10),
        for (final entry in candidates)
          ListTile(contentPadding:EdgeInsets.zero,autofocus:entry==candidates.first,
            leading:Icon(entry.settings?Icons.tune:Icons.storage_outlined),
            title:Text(entry.relative,softWrap:true),
            subtitle:Text([entry.format,entry.stamp.modified.toLocal().toString().split('.').first,
              (entry.stamp.bytes/1048576).toStringAsFixed(2)+' MiB'].join('  ·  ')),
            onTap:()=>Navigator.pop(ctx,entry)),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消'))],
    ));
    if (selected==null || !context.mounted || !recorder.owner) return;
    if (selected.stamp.bytes<1 || selected.stamp.bytes>512*1024*1024) {
      notice(context,ClientWords.of(context,'文件为空或超出大小限制'));
      return;
    }
    Future<bool> ready() async {
      final valid=await selected.unchanged();
      if (!context.mounted || !recorder.owner || ModalRoute.isCurrentOf(context)==false) return false;
      if (!valid) notice(context,ClientWords.of(context,'旧版资料仍在使用或已变化。请关闭旧客户端后重新选择。'));
      return valid;
    }
    if (!await ready()) return;
    final plan=await store.readClosedLegacy(selected.file);
    if (!await ready() || !context.mounted) return;
    await preview(context,plan,televisionOnly:plan.classic==ClassicImport.television,
        valid:()=>recorder.owner && context.mounted);
  }
}
