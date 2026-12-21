part of 'main.dart';

extension _LegacyFileLabel on LegacyDataFile {
  String get format=>settings?'3.x · Hive':relative.endsWith('pure_live_tv.db')
      ?'3.x · IPTV':'Pure Live · SQLite';
}

extension _LocalMigration on Host {
  Future<void> _openLegacyDirectory(BuildContext context) async {
    final folder=await FilePicker.pickDirectory(dialogTitle:ClientWords.of(context,'选择旧版资料目录'));
    if (folder==null || !context.mounted || !recorder.owner || ModalRoute.isCurrentOf(context)==false) return;
    if (folder.scheme!='file' || folder.path.isEmpty) {
      notice(context,ClientWords.of(context,'未找到旧版资料。也可直接选择数据库或 Hive 文件。'));
      return;
    }
    final source=Directory.fromUri(folder);
    if (!source.isAbsolute) throw const FormatException('目录无效');
    final root=Directory(await source.resolveSymbolicLinks());
    final candidates=await LegacyDataFile.find(root);
    if (!context.mounted || !recorder.owner || ModalRoute.isCurrentOf(context)==false) return;
    if (candidates.isEmpty) {
      notice(context,ClientWords.of(context,'未找到旧版资料。也可直接选择数据库或 Hive 文件。'));
      return;
    }
    final selected=await showDialog<LegacyDataFile>(context:context,builder:(ctx)=>AlertDialog(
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
            onTap:()=>_closeBackupDialog(ctx,entry)),
      ])),
      actions:[TextButton(onPressed:()=>_closeBackupDialog<LegacyDataFile>(ctx),child:const AstraText('取消'))],
    ));
    if (selected==null || !context.mounted || !recorder.owner || ModalRoute.isCurrentOf(context)==false) return;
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
