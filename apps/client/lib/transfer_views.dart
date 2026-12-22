part of 'main.dart';

class _TransferComparison extends StatelessWidget {
  const _TransferComparison({required this.local,required this.incoming,required this.combined,
    required this.history,required this.importedHistory,this.replacing=false});
  final bool replacing;
  final int local,incoming,combined,history,importedHistory;

  @override Widget build(BuildContext context) {
    final colors=Theme.of(context).colorScheme;
    String label(String key)=>ClientWords.of(context,key);
    Widget column(String from,int count,int events) => Padding(
      padding:const EdgeInsets.all(8),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(label(from),style:Theme.of(context).textTheme.titleMedium),
        const SizedBox(height:8),
        Text(label('平台关注')+' · '+count.toString()),
        Text(label('观看历史')+' · '+events.toString()),
      ]));
    return Container(margin:const EdgeInsets.only(bottom:14),padding:const EdgeInsets.all(6),
      decoration:BoxDecoration(color:colors.surfaceContainer,borderRadius:BorderRadius.circular(14)),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        // Intrinsic dialog sizing must work before the final width is known.
        Wrap(spacing:12,runSpacing:4,alignment:WrapAlignment.spaceBetween,children:[
          column('本机',local,history),column('备份',incoming,importedHistory),
        ]),
        const Divider(),
        Padding(padding:const EdgeInsets.all(8),child:Text(
          label(replacing?'恢复后':'合并后')+' · '+label('平台关注')+' '+combined.toString(),
          style:TextStyle(color:colors.primary,fontWeight:FontWeight.w600))),
      ]));
  }
}

typedef _RestoreSelection = ({Set<DataPart> parts, bool replace});

// A second tap or remote activation can arrive during a dialog's exit
// animation. It belongs only to the dialog that received the first one.
void _closeBackupDialog<T>(BuildContext context,[T? result]) {
  if (context.mounted && ModalRoute.of(context)?.isCurrent==true) {
    Navigator.pop<T>(context,result);
  }
}

// A device connection owns its confirmation, preview and any nested picker.
// A timeout removes those exact routes, including a picker above its preview.
Future<T?> _transferDialog<T>({required BuildContext context,required WidgetBuilder builder,
    Set<Route<dynamic>>? routes}) async {
  if (routes==null) return showDialog<T>(context:context,builder:builder);
  if (!context.mounted || ModalRoute.of(context)?.isCurrent==false) return null;
  final navigator=Navigator.of(context,rootNavigator:true);
  final route=DialogRoute<T>(context:context,builder:builder,
      themes:InheritedTheme.capture(from:context,to:navigator.context));
  routes.add(route);
  try {
    return await navigator.push<T>(route);
  } finally {
    routes.remove(route);
  }
}

Future<_RestoreSelection?> _chooseRestore(BuildContext context,TransferPlan full,
    Set<DataPart> selected,bool replace,{required Set<DataPart> conflicts,Set<Route<dynamic>>? routes}) {
  final counts=full.sections;
  if (counts.isEmpty || !context.mounted || ModalRoute.of(context)?.isCurrent==false) {
    return Future<_RestoreSelection?>.value();
  }
  final chosen=selected.intersection(counts.keys.toSet());
  final previousReplace=replace;
  var resetToMerge=false;
  // Tag and alert destinations may change when the user selects follows.
  // Only preclude replacements independent of the other sections here.
  final mergeOnly={...full.incomplete,...conflicts.intersection({DataPart.history,DataPart.follows})};
  if (chosen.isEmpty || chosen.any(mergeOnly.contains)) replace=false;
  final tv=TelevisionSettings.active(context);
  return _transferDialog<_RestoreSelection>(context:context,routes:routes,builder:(dialog)=>StatefulBuilder(
    builder:(ctx,redraw) {
      final all=chosen.length==counts.length;
      final affected=chosen.intersection(mergeOnly);
      final replaceable=chosen.isNotEmpty && affected.isEmpty;
      final canPreview=chosen.isNotEmpty || full.hasAttachments;
      void select(VoidCallback change)=>redraw((){
        change();
        // Replacement is scoped to the exact groups the user saw.
        // Changing the scope requires choosing replacement again.
        if (replace) resetToMerge=true;
        replace=false;
      });
      void setReplacement(bool value)=>redraw(() {
        resetToMerge=false;
        replace=value && replaceable;
      });
      void toggle(DataPart part)=>select((){
        if (!chosen.remove(part)) chosen.add(part);
      });
      void toggleAll()=>select((){
        if (all) { chosen.clear(); } else { chosen.addAll(counts.keys); }
      });
      void preview() {
        if (!canPreview || replace && !replaceable) return;
        // Stay in the existing preview when nothing changed. Rebuilding
        // the plan would discard pending note, history and attachment picks.
        final same=chosen.length==selected.length && chosen.containsAll(selected) && replace==previousReplace;
        _closeBackupDialog<_RestoreSelection>(dialog,same?null:
            (parts:Set<DataPart>.unmodifiable(chosen),replace:replace));
      }
      final color=Theme.of(ctx).colorScheme;
      Widget check(String title,bool value,VoidCallback act,{bool first=false}) {
        if (tv) return TelevisionSettings.row(title,act,checked:value,first:first);
        return CheckboxListTile(contentPadding:EdgeInsets.zero,title:Text(title),
            controlAffinity:ListTileControlAffinity.leading,tristate:first,
            value:first && !all && chosen.isNotEmpty?null:value,onChanged:(_)=>act());
      }
      String label(String key)=>ClientWords.of(ctx,key);
      return AlertDialog(scrollable:true,title:const AstraText('选择恢复内容'),
        content:SizedBox(width:480,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,
          children:[
            check(label('全选')+' · '+ClientWords.of(ctx,'已选择 {count} 项',
              args:{'count':chosen.length}),all,toggleAll,first:true),
            const Divider(),
            for (final item in DataPart.values)
              if (counts.containsKey(item))
                check(label(item.title)+' · '+counts[item].toString(),chosen.contains(item),()=>toggle(item)),
            const Divider(),
            if (affected.isNotEmpty)
              Text(label('仅可合并')+' · '+affected.map((p)=>label(p.title)).join(' / '),
                  style:TextStyle(color:color.error)),
            if (chosen.isEmpty && canPreview) const AstraText('仅合并在预览页单独勾选的内容。')
            else if (chosen.isEmpty) AstraText('未选择要导入的记录',style:TextStyle(color:color.error)),
            if (tv) TelevisionSettings.row('替换所选内容',()=>setReplacement(!replace),
                busy:!replaceable,checked:replace,translate:true)
            else SwitchListTile(contentPadding:EdgeInsets.zero,title:const AstraText('替换所选内容'),
                value:replace,onChanged:replaceable?setReplacement:null),
            if (resetToMerge) Semantics(
              liveRegion:true,child:const AstraText('选择已更改，已切回合并。')),
            AstraText(replace?'替换将删除所选分组中仅本机有的记录。其他分组不变，另选的设备资料仅合并。':'默认合并，重复项优先保留本机资料。',
              style:TextStyle(color:replace?color.error:color.onSurfaceVariant)),
            const SizedBox(height:8),
            if (full.hasAttachments && chosen.isNotEmpty)
              Text(label('仅可合并')+' · '+[
                if (full.serverAddresses.isNotEmpty) label('WebDAV'),
                if (full.television?.empty==false) label('网络电视'),
                if (!full.recording.empty) label('录制任务'),
                if (full.interactions.isNotEmpty) label('本地互动记录'),
                if (!full.video.empty) label('视频'),
                if (!full.music.empty) label('音乐'),
                if (full.observations.isNotEmpty) label('观看记录'),
                if (full.activity.words.isNotEmpty) label('搜索记录'),
                if (full.activity.excluded.isNotEmpty) label('搜索范围'),
                if (full.activity.hasWall() || full.activity.hasWall(tv:true)) label('多画面'),
              ].join(' / ')),
          ])),
        actions:[
          TextButton(onPressed:()=>_closeBackupDialog<_RestoreSelection>(dialog),child:const AstraText('取消')),
          FilledButton(onPressed:!canPreview || replace && !replaceable?null:preview,child:const AstraText('查看预览')),
        ]);
    }));
}

/// Preview data is local to the dialog. Closing a detail sheet without
/// applying it leaves the previous choices intact.
final class _RestoreChoices {
  final notes=<String>{};
  final links=<int>{};
  bool grow=false;
}

class _RestoreOptions extends StatefulWidget {
  const _RestoreOptions(this.review,this.choices,{this.routes});
  final Set<Route<dynamic>>? routes;
  final TransferReview review;
  final _RestoreChoices choices;
  @override
  State<_RestoreOptions> createState()=>_RestoreOptionsState();
}

class _RestoreOptionsState extends State<_RestoreOptions> {
  TransferReview get review=>widget.review;
  _RestoreChoices get choices=>widget.choices;

  Future<void> _compare(bool notes) async {
    if (!mounted || ModalRoute.of(context)?.isCurrent==false) return;
    final review=widget.review,choices=widget.choices;
    final selected=<int>{
      if (notes)
        for (final (i,row) in review.notes.indexed)
          if (choices.notes.contains(row.room.id.key)) i,
      if (!notes)
        for (final index in choices.links)
          if (index>=0 && index<review.associations.length && !review.associations[index].exceedsLimit) index,
    };
    final count=notes?review.notes.length:review.associations.length;
    final tv=TelevisionSettings.active(context);
    final apply=await _transferDialog<bool>(context:context,routes:widget.routes,builder:(dialog)=>StatefulBuilder(
      builder:(ctx,redraw) {
        final colors=Theme.of(ctx).colorScheme;
        final material=MaterialLocalizations.of(ctx);
        String day(int at)=>material.formatMediumDate(DateTime.fromMillisecondsSinceEpoch(at));
        String room(Room r)=>r.name==r.id.value?r.id.key:r.name+' · '+r.id.key;
        Widget section(String label,String body) => Padding(
          padding:const EdgeInsets.only(top:8),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(label,style:Theme.of(ctx).textTheme.labelLarge?.copyWith(color:colors.onSurfaceVariant)),
            const SizedBox(height:2),
            Text(body,style:Theme.of(ctx).textTheme.bodyLarge),
          ]));
        Widget row(int index) {
          final checked=selected.contains(index);
          final comparison=<Widget>[];
          String title,choice;
          bool enabled=true;
          if (notes) {
            final item=review.notes[index];
            title=room(item.room);
            choice='使用备份备注';
            comparison.add(section('本机 · '+day(item.localAt),item.local));
            comparison.add(section('备份 · '+day(item.incomingAt),item.incoming));
          } else {
            final item=review.associations[index];
            title='合并后共 '+item.count.toString()+' 个直播间';
            enabled=!item.exceedsLimit;
            choice=enabled?'合并这些关联组':'超过每组 32 间的上限，保留本机关联';
            for (final (number,group) in item.existing.take(32).indexed) {
              comparison.add(section('本机第 '+(number+1).toString()+' 组',group.map(room).join('、')));
            }
            if (item.additions.isNotEmpty) {
              comparison.add(section('备份新增',item.additions.take(32).map(room).join('、')));
            }
            if (item.existing.length>32 || item.additions.length>32) {
              comparison.add(const Text('超出上限，仅展示部分成员。'));
            }
          }
          void toggle() {
            if (!enabled) return;
            redraw((){ if (!selected.remove(index)) selected.add(index); });
          }
          return Card(
            margin:const EdgeInsets.only(bottom:12),
            color:checked?colors.secondaryContainer:colors.surfaceContainerLow,
            child:Padding(padding:const EdgeInsets.all(14),
              child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                Text(title,style:Theme.of(ctx).textTheme.titleMedium),
                ...comparison,const SizedBox(height:10),
                if (tv) TelevisionSettings.row(choice,toggle,first:index==0,busy:!enabled,checked:checked)
                else CheckboxListTile(contentPadding:EdgeInsets.zero,title:Text(choice),value:checked,
                    onChanged:enabled?(_)=>toggle():null),
              ])));
        }
        final heading=Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(notes?'对照房间备注':'对照关联组',style:Theme.of(ctx).textTheme.titleLarge),
          const SizedBox(height:6),
          Text('未选项目保留本机内容，确认导入后生效。',style:TextStyle(color:colors.onSurfaceVariant)),
          const SizedBox(height:12),
        ]);
        final compact=MediaQuery.sizeOf(ctx).height<400 || MediaQuery.textScalerOf(ctx).scale(16)>24;
        return Dialog(insetPadding:const EdgeInsets.symmetric(horizontal:16,vertical:18),
          child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:630,maxHeight:690),
            child:Padding(padding:const EdgeInsets.fromLTRB(16,16,16,8),
              child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                if (!compact) heading,
                Expanded(child:ListView.builder(itemCount:compact?count+1:count,itemBuilder:(_,i)=>
                    compact && i==0?heading:row(compact?i-1:i))),
                Align(alignment:Alignment.centerRight,child:Wrap(spacing:8,children:[
                  TextButton(onPressed:()=>_closeBackupDialog(dialog,false),child:const AstraText('取消')),
                  FilledButton(onPressed:()=>_closeBackupDialog(dialog,true),
                      child:Text('保留选择（'+selected.length.toString()+'）')),
                ])),
              ]))));
      }));
    if (!mounted || apply!=true || !identical(review,widget.review) || !identical(choices,widget.choices)) return;
    setState((){
      if (notes) {
        choices.notes..clear()..addAll(selected.map((i)=>review.notes[i].room.id.key));
      } else {
        choices.links..clear()..addAll(selected);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final tv=TelevisionSettings.active(context);
    Widget action(bool notes) {
      final n=notes?review.notes.length:review.associations.length;
      final chosen=notes?choices.notes.length:choices.links.length;
      final title=notes?'备注不同 · $n 间':'关联组交叉 · $n 项';
      final detail=chosen==0?'保留本机，点击对照':notes?'采用备份备注 $chosen 间':'合并 $chosen 项';
      if (tv) return TelevisionSettings.row(title,()=>_compare(notes),value:detail);
      return ListTile(contentPadding:EdgeInsets.zero,title:Text(title),subtitle:Text(detail),
          trailing:const Icon(Icons.chevron_right),onTap:()=>_compare(notes));
    }
    final limit='将历史上限从 '+review.historyLimit.toString()+' 扩至 '+review.fullHistoryCount.toString()+' 条';
    void grow()=>setState(()=>choices.grow=!choices.grow);
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if (review.notes.isNotEmpty) action(true),
      if (review.associations.isNotEmpty) action(false),
      if (review.omitted>0) ...[
        const SizedBox(height:8),
        if (choices.grow)
          Text(review.historyConflicts>0?'将保留本机历史和没有主播冲突的备份历史。':'将保留所有本机和备份历史。')
        else
          Text('按当前上限会跳过备份中的 '+review.omitted.toString()+' 条历史。本机已有记录保留。'),
        if (tv) TelevisionSettings.row(limit,grow,checked:choices.grow)
        else CheckboxListTile(contentPadding:EdgeInsets.zero,title:Text(limit),
          value:choices.grow,onChanged:(_)=>grow()),
      ],
    ]);
  }
}

class _DavDiagram extends StatefulWidget {
  const _DavDiagram();
  @override State<_DavDiagram> createState()=>_DavDiagramState();
}

class _DavDiagramState extends State<_DavDiagram> {
  final controller=TransformationController();
  @override void dispose() { controller.dispose();super.dispose(); }
  void zoom(double change,Size size) {
    final matrix=controller.value.clone();
    final center=controller.toScene(size.center(Offset.zero));
    final old=matrix.getMaxScaleOnAxis();
    final factor=(old*change).clamp(1.0,4.0)/old;
    if (old*factor<=1.001) {
      controller.value=Matrix4.identity();
      return;
    }
    matrix..translateByDouble(center.dx,center.dy,0,1)
      ..scaleByDouble(factor,factor,1,1)..translateByDouble(-center.dx,-center.dy,0,1);
    controller.value=matrix;
  }

  Widget _node(IconData icon,String title,String detail)=>Container(
    decoration:BoxDecoration(color:const Color(0xff202939),border:Border.all(color:const Color(0xff45546e)),
      borderRadius:BorderRadius.circular(20)),padding:const EdgeInsets.all(18),
    child:Column(mainAxisSize:MainAxisSize.min,children:[
      Icon(icon,size:40,color:const Color(0xffacccff)),
      const SizedBox(height:10),
      Text(title,textAlign:TextAlign.center,style:const TextStyle(color:Colors.white,fontSize:20,fontWeight:FontWeight.w600)),
      const SizedBox(height:6),
      Text(detail,textAlign:TextAlign.center,style:const TextStyle(color:Color(0xffcbd8ed),fontSize:16,height:1.5)),
    ]));

  @override Widget build(BuildContext context)=>Scaffold(
    backgroundColor:const Color(0xff101620),
    appBar:AppBar(backgroundColor:const Color(0xff101620),foregroundColor:Colors.white,
      title:const Text('WebDAV 备份流程'),leading:IconButton(autofocus:true,tooltip:'关闭',
        onPressed:()=>Navigator.pop(context),icon:const Icon(Icons.close))),
    body:SafeArea(child:Column(children:[
      Expanded(child:LayoutBuilder(builder:(ctx,box){
        size=box.biggest;
        final wide=box.maxWidth>=box.maxHeight;
        return InteractiveViewer(transformationController:controller,minScale:1,maxScale:4,
          child:Center(child:FittedBox(fit:BoxFit.scaleDown,child:SizedBox(width:wide?850:328,
            child:Padding(padding:const EdgeInsets.all(18),child:Flex(
              direction:wide?Axis.horizontal:Axis.vertical,mainAxisSize:MainAxisSize.min,children:[
                for (final (i,node) in [
                  _node(Icons.devices_outlined,'这台设备','选择资料与设置\n或仅关注和分区'),
                  _node(Icons.cloud_outlined,'WebDAV 目录','手动上传或到期备份\n仅保留设定份数'),
                  _node(Icons.preview_outlined,'另一台设备','手动选择备份\n先预览再合并'),
                ].indexed) ...[
                  if (i>0) Padding(padding:const EdgeInsets.all(8),child:Icon(
                    wide?Icons.arrow_forward:Icons.arrow_downward,color:const Color(0xffa2bbdf))),
                  SizedBox(width:wide?236:290,child:node),
                ],
              ]))))));
      })),
      Padding(padding:const EdgeInsets.symmetric(horizontal:20),child:Text(
        '自动备份只上传。默认排除账号，开启后使用独立备份口令。登录记录仅限原设备密钥恢复。',textAlign:TextAlign.center,
        style:Theme.of(context).textTheme.bodyLarge?.copyWith(color:Colors.white))),
      Builder(builder:(ctx)=>Wrap(spacing:10,crossAxisAlignment:WrapCrossAlignment.center,children:[
        IconButton(tooltip:'缩小',color:Colors.white,onPressed:()=>zoom(.8,_viewport()),icon:const Icon(Icons.remove)),
        TextButton(onPressed:()=>controller.value=Matrix4.identity(),child:const Text('复位',style:TextStyle(color:Colors.white))),
        IconButton(tooltip:'放大',color:Colors.white,onPressed:()=>zoom(1.25,_viewport()),icon:const Icon(Icons.add)),
      ])),
    ])));
  Size size=Size.zero;
  Size _viewport()=>size;
}

/// Keep the native picker for document providers and iCloud. Televisions with
/// no document UI can also navigate a single, already accessible directory.
extension _BackupFileSource on Host {
  Future<TransferPlan?> _readBackup(BuildContext context,bool legacy) async {
    if (legacy && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS)) {
      final previous=await PriorInstallation.find(root.parent);
      if (!context.mounted || !recorder.owner || ModalRoute.isCurrentOf(context)==false) return null;
      if (previous!=null) {
        final local=await showDialog<bool>(context:context,builder:(ctx)=>SimpleDialog(
          title:const AstraText('旧版数据迁移'),
          children:[
            ListTile(autofocus:true,leading:const Icon(Icons.storage_outlined),
              title:const AstraText('预览本机旧版资料'),
              subtitle:const AstraText('导入时先查看预览，再选择合并范围。'),
              onTap:()=>_closeBackupDialog(ctx,true)),
            ListTile(leading:const Icon(Icons.folder_open_outlined),
              title:const AstraText('选择其他文件'),
              onTap:()=>_closeBackupDialog(ctx,false)),
            ListTile(title:const AstraText('取消'),onTap:()=>_closeBackupDialog<bool>(ctx)),
          ],
        ));
        if (local==null || !context.mounted || !recorder.owner ||
            ModalRoute.isCurrentOf(context)==false) return null;
        if (local) {
          try {
            final plan=await previous.preview(store);
            if (!context.mounted || !recorder.owner || ModalRoute.isCurrentOf(context)==false) return null;
            return plan;
          } on FormatException catch (e) {
            if (context.mounted) {
              notice(context,ClientWords.of(context,e.message=='旧版资料仍在使用或已变化。请关闭旧客户端后重新选择。' ||
                  e.message=='文件为空或超出大小限制' ? e.message : '请检查所选的旧版数据库'));
            }
            return null;
          }
        }
      }
    }
    final limit=legacy?512*1024*1024:32*1024*1024;
    Future<TransferPlan?> decode(File file,String name) async {
      if (await file.length()>limit) throw const Failure(Problem.malformed,'所选文件超过大小限制');
      if (legacy) return store.readLegacy(file);
      final bytes=await _readSelection(file,limit);
      if (!context.mounted) return null;
      return _decodeBackup(context,bytes,name);
    }
    return _selectBackup<TransferPlan>(context,legacy,limit,decode);
  }

  Future<Map<int,int>?> _matchRecordingPositions(BuildContext context,RecordingSelection plan) =>
      _selectBackup<Map<int,int>>(context,true,512*1024*1024,
          (source,_)=>RecordingImport.matchPositions(source,plan.positionKeys),rememberDirectory:null);

  Future<T?> _selectBackup<T>(BuildContext context,bool legacy,int limit,
      Future<T?> Function(File,String) decode,{String? rememberDirectory='backupDirectory'}) async {
    Future<T?> system()=>document<T?>(limit,decode,rememberDirectory:rememberDirectory);
    if (!TelevisionSettings.active(context)) {
      try {
        return await system();
      } on MissingPluginException {
        if (!context.mounted) return null;
      }
    }
    final source=await showDialog<int>(context:context,builder:(ctx)=>SimpleDialog(
      title:const AstraText('选择备份文件'),children:[
        for (final (index,label) in const ['系统文件选择器','浏览下载目录','选择其他文件夹'].indexed)
          ListTile(autofocus:index==0,title:Text(label),onTap:()=>_closeBackupDialog(ctx,index)),
      ]));
    if (source==null || !context.mounted) return null;
    if (source==0) {
      try {
        return await system();
      } on MissingPluginException {
        if (!context.mounted) return null;
        notice(context,'系统选择器不可用，正在打开下载目录');
      }
    }
    Directory? directory;
    if (source==2) {
      final chosen=await FilePicker.pickDirectory(dialogTitle:'选择备份所在文件夹',
        initialDirectory:await _lastDirectory(rememberDirectory));
      if (chosen==null) return null;
      if (chosen.scheme=='file' && chosen.path.isNotEmpty) directory=Directory.fromUri(chosen);
    } else {
      directory=await getDownloadsDirectory();
    }
    if (!context.mounted) return null;
    if (directory==null || !directory.isAbsolute) {
      notice(context,'没有可浏览的本地目录，请使用系统文件选择器');
      return null;
    }
    final rootPath=await directory.resolveSymbolicLinks();
    if (!context.mounted) return null;
    final selected=await showDialog<File>(context:context,builder:(_)=>
      _BackupBrowser(Directory(rootPath),legacy));
    if (selected==null || !context.mounted) return null;
    if (await FileSystemEntity.type(selected.path,followLinks:false)!=FileSystemEntityType.file ||
        !Uri.file(await selected.resolveSymbolicLinks()).toString().startsWith(Directory(rootPath).uri.toString())) {
      throw const Failure(Problem.cancelled,'文件位置已变更，请重新选择');
    }
    if (!context.mounted) return null;
    return decode(selected,selected.uri.pathSegments.last);
  }
}

class _BackupBrowser extends StatefulWidget {
  const _BackupBrowser(this.root,this.legacy);
  final Directory root;
  final bool legacy;
  @override State<_BackupBrowser> createState()=>_BackupBrowserState();
}

class _BackupBrowserState extends State<_BackupBrowser> {
  late final stack=<Directory>[widget.root];
  final offsets=<double>[];
  final scroll=ScrollController(keepScrollOffset:false);
  final anchor=FocusNode(debugLabel:'备份目录项');
  final retry=FocusNode(debugLabel:'刷新备份目录');
  final apply=FocusNode(debugLabel:'预览选中的备份');
  static final _backupExtension=RegExp(r'\.(txt|json|gz|plb)$',caseSensitive:false);
  String? focusPath,lastFocused;
  List<FileSystemEntity> entries=const [];
  File? selected;
  int job=0;
  bool busy=false;
  String? error;
  String _leaf(FileSystemEntity entry)=>entry.uri.pathSegments.lastWhere((s)=>s.isNotEmpty,orElse:()=>'目录');

  @override void initState() { super.initState();unawaited(_list()); }
  @override void dispose() {
    job++;
    anchor.dispose();
    retry.dispose();
    apply.dispose();
    scroll.dispose();
    super.dispose();
  }

  double get _offset=>scroll.hasClients?scroll.offset:0.0;
  Future<void> _list({String? reveal,double offset=0}) async {
    final ticket=++job;
    final directory=stack.last;
    setState(() { busy=true;entries=const [];error=null;selected=null;lastFocused=null; });
    if (scroll.hasClients) scroll.jumpTo(0);
    try {
      if (await FileSystemEntity.type(directory.path,followLinks:false)!=FileSystemEntityType.directory ||
          !Directory(await directory.resolveSymbolicLinks()).uri.toString().startsWith(widget.root.uri.toString())) {
        throw const FormatException();
      }
      final rows=<FileSystemEntity>[];
      await for (final entry in directory.list(followLinks:false)) {
        if (!mounted || job!=ticket) return;
        if (entry is Directory || entry is File && (widget.legacy ||
            _backupExtension.hasMatch(_leaf(entry)))) rows.add(entry);
      }
      if (!mounted || ticket!=job) return;
      rows.sort((a,b) {
        if ((a is Directory)!=(b is Directory)) return a is Directory?-1:1;
        return _leaf(a).toLowerCase().compareTo(_leaf(b).toLowerCase());
      });
      entries=rows;
    } catch (_) {
      if (mounted && job==ticket) error='目录不可读，请返回上级或用系统文件选择器打开';
    } finally {
      if (mounted && job==ticket) {
        final found=reveal!=null && entries.any((row)=>row.path==reveal);
        setState((){
          busy=false;
          focusPath=found?reveal:entries.firstOrNull?.path;
        });
        WidgetsBinding.instance.addPostFrameCallback((_){
          if (!mounted || job!=ticket || ModalRoute.of(context)?.isCurrent!=true) return;
          if (found && scroll.hasClients && scroll.position.hasContentDimensions) {
            scroll.jumpTo(offset.clamp(0.0,scroll.position.maxScrollExtent).toDouble());
          }
          // A lazy row can attach after jumpTo. The focus request is
          // fulfilled when its node joins the rebuilt list.
          if (TelevisionSettings.active(context)) {
            (entries.isEmpty?retry:anchor).requestFocus();
          }
        });
      }
    }
  }

  void _up() {
    if (stack.length<2) return;
    final child=stack.removeLast();
    unawaited(_list(reveal:child.path,offset:offsets.removeLast()));
  }

  void _pick(int index,FileSystemEntity entry) {
    if (busy || !mounted || ModalRoute.of(context)?.isCurrent!=true ||
        index>=entries.length || !identical(entries[index],entry)) return;
    if (entry is Directory) {
      offsets.add(_offset);
      stack.add(entry);
      unawaited(_list());
    } else if (entry is File) {
      setState(()=>selected=entry);
      if (TelevisionSettings.active(context)) {
        WidgetsBinding.instance.addPostFrameCallback((_){
          if (mounted && identical(selected,entry) && ModalRoute.of(context)?.isCurrent==true) {
            apply.requestFocus();
          }
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows=entries;
    return PopScope<File>(
    canPop:stack.length==1,onPopInvokedWithResult:(didPop,_) { if(!didPop) _up(); },
    child:Focus(canRequestFocus:false,skipTraversal:true,onKeyEvent:(_,event) {
      if (event is KeyRepeatEvent && const [LogicalKeyboardKey.select,LogicalKeyboardKey.enter,
          LogicalKeyboardKey.numpadEnter,LogicalKeyboardKey.space,LogicalKeyboardKey.gameButtonA].contains(event.logicalKey)) {
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },child:Dialog(child:ConstrainedBox(constraints:const BoxConstraints(maxHeight:640,maxWidth:690),
      child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[
          IconButton(tooltip:'上一级',onPressed:stack.length>1?_up:null,icon:const Icon(Icons.arrow_upward)),
          Expanded(child:Text(stack.map(_leaf).join(' / '),maxLines:2,overflow:TextOverflow.ellipsis)),
          IconButton(tooltip:'刷新目录',focusNode:retry,
            onPressed:busy?null:()=>_list(reveal:lastFocused??selected?.path,offset:_offset),
            icon:const Icon(AstraIcons.refresh)),
        ]),
        if (busy) const LinearProgressIndicator(),
        Expanded(child:!busy && rows.isEmpty?Center(child:Text(error??'此目录中没有可选文件')):
          ListView.builder(controller:scroll,itemCount:rows.length,itemBuilder:(ctx,i) {
            final item=rows[i],chosen=selected?.path==item.path;
            return Focus(key:ValueKey(item.path),skipTraversal:true,canRequestFocus:false,
              onFocusChange:(focused){ if (focused) lastFocused=item.path; },
              child:ListTile(focusNode:item.path==focusPath?anchor:null,
                autofocus:i==0 && item.path==focusPath,selected:chosen,
                leading:Icon(item is Directory?Icons.folder_outlined:Icons.description_outlined),
                title:Text(_leaf(item),maxLines:2,overflow:TextOverflow.ellipsis),
                trailing:item is Directory?const Icon(Icons.chevron_right):chosen?const Icon(Icons.check):null,
                onTap:()=>_pick(i,item)));
          })),
        const Divider(),
        OverflowBar(spacing:10,children:[
          TextButton(onPressed:()=>_closeBackupDialog<File>(context),child:const AstraText('取消')),
          FilledButton(focusNode:apply,onPressed:selected==null || busy?null:(){
            if (!busy && selected!=null) _closeBackupDialog<File>(context,selected);
          },
            child:const Text('选择并预览')),
        ]),
      ]))))));
  }
}

typedef _LocalCopy=({String name,DateTime modified,int bytes});

extension _ManagedCopies on Host {
  Directory get _copies=>Directory(root.path+'/local-backups');

  Future<File> _localTarget(String name) async {
    if (!RegExp(r'^PureLive-(?:favorites|profile|data)-\d{4}-\d{2}-\d{2}-\d{6}(?:-\d{6})?\.(?:json(?:\.gz)?|plb)$').hasMatch(name)) {
      throw const FormatException();
    }
    await _copies.create(recursive:true);
    if (await FileSystemEntity.type(_copies.path,followLinks:false)!=FileSystemEntityType.directory) {
      throw const FormatException();
    }
    return File(_copies.path+'/'+name);
  }

  Future<void> _writeLocal(String name,Uint8List data) async {
    final file=await _localTarget(name);
    // Publish only after a complete flush. The list rejects the temporary
    // suffix. Exclusive creation also serializes same-name writers.
    final stage=File(file.path+'.part');
    await stage.create(exclusive:true);
    try {
      await stage.writeAsBytes(data,flush:true);
      if (await stage.length()!=data.length ||
          await FileSystemEntity.type(file.path,followLinks:false)!=FileSystemEntityType.notFound) {
        throw const FormatException('备份名称冲突或写入未完成');
      }
      await stage.rename(file.path);
    } catch (_) {
      try { await stage.delete(); } on FileSystemException { /* Preserve the original failure. */ }
      rethrow;
    }
  }

  Future<_LocalCopy> _localInfo(String name) async {
    final file=await _localTarget(name);
    if (await FileSystemEntity.type(file.path,followLinks:false)!=FileSystemEntityType.file) {
      throw const FormatException();
    }
    final info=await file.stat();
    return (name:name,modified:info.modified,bytes:info.size);
  }
}

class _LocalBackups extends StatefulWidget {
  const _LocalBackups(this.host);
  final Host host;
  @override State<_LocalBackups> createState()=>_LocalBackupsState();
}

class _LocalBackupsState extends State<_LocalBackups> {
  Host get host=>widget.host;
  final keyFocus=_BackupFocus();
  @override void dispose(){keyFocus.dispose();super.dispose();}
  List<_LocalCopy> entries=const [];
  bool busy=false,opening=false;
  String? error;
  @override void initState() { super.initState();unawaited(_refresh()); }

  Future<void> _refresh([Future<void> Function()? action]) async {
    if (!mounted || busy) return;
    setState(() {busy=true;error=null;});
    const failed='本机备份操作未完成，请刷新列表并检查可用空间';
    try {
      if (action!=null) {
        try {
          await action();
        } on Failure catch (e) {
          error=e.description;
        } on FormatException {
          error='读取未完成，请核对文件内容和版本';
        } catch (_) {
          error=failed;
        }
        if (mounted && error!=null) notice(context,error!);
      }
      // A failed operation can itself mean a file was removed elsewhere.
      // Refresh even then so the remote has a real row to return to.
      if (!mounted) return;
      final list=<_LocalCopy>[];
      final folder=host._copies;
      final type=await FileSystemEntity.type(folder.path,followLinks:false);
      if (type==FileSystemEntityType.directory) {
        await for (final entry in folder.list(followLinks:false)) {
          if (!mounted) return;
          if (entry is! File) continue;
          try {
            list.add(await host._localInfo(entry.uri.pathSegments.last));
          } on FormatException { continue; }
            on FileSystemException { error??=failed; }
        }
      } else if (type!=FileSystemEntityType.notFound) {
        error??=failed;
      }
      entries=list..sort((a,b){
        final date=b.modified.compareTo(a.modified);
        return date!=0?date:a.name.compareTo(b.name);
      });
    } catch (_) {
      error??=failed;
    } finally {
      if (mounted) setState(()=>busy=false);
    }
  }

  Future<void> _open(_LocalCopy item,{bool direct=false}) async {
    if (!mounted || busy || opening || ModalRoute.of(context)?.isCurrent!=true) return;
    opening=true;
    try {
      await _act(item,direct);
    } finally {
      opening=false;
    }
  }

  Future<void> _act(_LocalCopy item,bool direct) async {
    final route=ModalRoute.of(context);
    bool current()=>mounted && route?.isCurrent==true;
    final choice=direct?0:await showDialog<int>(context:context,builder:(ctx)=>SimpleDialog(
      title:Text(item.name),children:[
        for (final (i,label) in const ['预览并恢复','导出副本','删除本机备份'].indexed)
          ListTile(title:Text(label,style:i==2?TextStyle(color:Theme.of(ctx).colorScheme.error):null),
            autofocus:i==0,onTap:()=>_closeBackupDialog(ctx,i)),
      ]));
    if (!current() || choice==null) return;
    if (choice==2) {
      final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
        scrollable:true,title:const Text('删除本机备份？'),
        content:Text(item.name+'\n\n删除后不可恢复。当前资料、其他本机备份和云端文件都会保留。'),
        actions:[
          TextButton(autofocus:true,onPressed:()=>_closeBackupDialog(ctx,false),child:const AstraText('取消')),
          FilledButton(style:FilledButton.styleFrom(backgroundColor:Theme.of(ctx).colorScheme.error,
            foregroundColor:Theme.of(ctx).colorScheme.onError),
             onPressed:()=>_closeBackupDialog(ctx,true),child:const Text('删除备份')),
        ]));
      if (confirmed!=true || !current()) return;
    }
    await _refresh(() async {
      final target=await host._localTarget(item.name);
      Future<bool> unchanged() async {
        try {
          if (await host._localInfo(item.name)==item) return current();
        } on FormatException {
          // A missing or replaced file invalidates this selection.
        }
        if (current()) notice(context,'备份已更改，请重新选择');
        return false;
      }
      if (!await unchanged()) return;
      if (choice==2) {
        await target.delete();
        if (mounted) notice(context,'已删除选中的本机备份');
        return;
      }
      final bytes=await _readSelection(target,32*1024*1024);
      if (!current() || !await unchanged()) return;
      if (choice==0) {
        final plan=await host._decodeBackup(context,bytes,item.name,valid:()=>mounted);
        if (current() && plan!=null) await host.preview(context,plan,valid:current);
      } else {
        final location=await FilePicker.saveFile(fileName:item.name,bytes:bytes);
        if (location!=null && mounted) notice(context,'已导出备份副本');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final tv=TelevisionSettings.active(context);
    final positions=tv?<String,int>{for (final (i,file) in entries.indexed) file.name:i+1}:null;
    final body=ListView.builder(controller:keyFocus.list,
      padding:tv?const EdgeInsets.symmetric(horizontal:10,vertical:6):const EdgeInsets.all(16),
      itemCount:entries.length+1,
      findChildIndexCallback:positions==null?null:(key)=>key is ValueKey<String>?positions[key.value]:null,
      itemBuilder:(ctx,i) {
        if (i==0) return Column(crossAxisAlignment:tv?CrossAxisAlignment.stretch:CrossAxisAlignment.start,children:[
          const Text('仅显示此设备应用专用目录中的备份。卸载应用或清理应用数据前，请先将需要保留的备份导出。'),
          if (tv && entries.isNotEmpty)
            const Text('选中文件后按确认预览。长按确认、按菜单键或向右选择更多操作。'),
          const SizedBox(height:10),
          if (tv) ...[
            // The first frame is usually loading. Keep the TV traversal
            // targets mounted and focusable while their commands are busy.
            TelevisionSettings.row('创建压缩备份',()=>_refresh(()=>host._saveBackup(context,4,managed:true)),
              focus:keyFocus.header,first:true,busy:busy,icon:Icons.archive_outlined,translate:true),
            TelevisionSettings.row('仅备份关注',()=>_refresh(()=>host._saveBackup(context,2,managed:true)),
              busy:busy,icon:Icons.favorite_border,translate:true),
            TelevisionSettings.row('刷新备份列表',()=>_refresh(),busy:busy,icon:AstraIcons.refresh,translate:true),
          ] else Wrap(spacing:10,runSpacing:6,children:[
            FilledButton(focusNode:keyFocus.header,onPressed:busy?null:()=>_refresh(()=>host._saveBackup(context,4,managed:true)),
              child:const AstraText('创建压缩备份')),
            TextButton(onPressed:busy?null:()=>_refresh(()=>host._saveBackup(context,2,managed:true)),
              child:const AstraText('仅备份关注')),
            IconButton(tooltip:'刷新备份列表',onPressed:busy?null:()=>_refresh(),icon:const Icon(AstraIcons.refresh)),
          ]),
          if (busy) const LinearProgressIndicator(),
          if (error!=null) Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error))
          else if (!busy && entries.isEmpty) const Padding(padding:EdgeInsets.all(16),child:Text('还没有本机备份')),
        ]);
        final item=entries[i-1];
        final description=(item.name.endsWith('.plb')?'加密 · ':'')+item.modified.toLocal().toString().substring(0,16)+' · '+
          (item.bytes/1024).toStringAsFixed(1)+' KiB';
        if (tv) return _TvBackupEntry(keyFocus,item.name,description,i,key:ValueKey(item.name),
          busy:busy,activate:(more)=>_open(item,direct:!more));
        return GestureDetector(onSecondaryTap:busy?null:()=>_open(item),child:ListTile(
          leading:const Icon(Icons.description_outlined),title:Text(item.name),
          subtitle:Text(description),trailing:IconButton(tooltip:'备份操作',icon:const Icon(Icons.more_horiz),
            onPressed:busy?null:()=>_open(item)),enabled:!busy,onLongPress:()=>_open(item),
          onTap:()=>_open(item,direct:true)));
      });
    return tv?TelevisionSettings.page('本机备份管理',body):
        Scaffold(appBar:AppBar(title:const AstraText('本机备份管理')),body:SafeArea(child:body));
  }
}
