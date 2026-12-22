part of 'main.dart';

/// A file and its More button are distinct targets. Preserve the column when
/// the menu closes, then fall back to the next or previous row after deletion.
class _BackupFocus {
  final entries=<String,_TvBackupEntryState>{};
  final header=FocusNode(debugLabel:'备份目录操作');
  final list=ScrollController();
  bool closed=false;
  LogicalKeyboardKey? _openingKey;

  // A held OK must not also activate the dialog's initial action, even if
  // the hold outlasts the opening animation or its source row is recycled.
  void guardPress(LogicalKeyboardKey key) {
    if (_openingKey==null) FocusManager.instance.addEarlyKeyEventHandler(_guard);
    _openingKey=key;
  }
  void endPress() {
    if (_openingKey==null) return;
    _openingKey=null;
    FocusManager.instance.removeEarlyKeyEventHandler(_guard);
  }
  KeyEventResult _guard(KeyEvent event) {
    if (event.logicalKey!=_openingKey) return KeyEventResult.ignored;
    if (event is KeyUpEvent || event is KeyDownEvent) endPress();
    // A fresh press is usable even if a remote dropped the previous key-up.
    return event is KeyDownEvent?KeyEventResult.ignored:KeyEventResult.handled;
  }
  void dispose(){closed=true;endPress();entries.clear();header.dispose();list.dispose();}

  bool moveTo(int position,bool more) {
    final target=entries.values.where((e)=>e.mounted && e.widget.position==position).firstOrNull;
    if (target==null) return false;
    (more?target.extra:target.main).requestFocus();
    return true;
  }

  void restore(ModalRoute<dynamic> route,String name,int position,bool more) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (closed || !route.isCurrent) return;
      final candidates=entries.values.where((e)=>e.mounted && !e.widget.busy).toList()
        ..sort((a,b)=>(a.widget.position-position).abs().compareTo((b.widget.position-position).abs()));
      final row=candidates.where((e)=>e.widget.name==name).firstOrNull??candidates.firstOrNull;
      if (row!=null && row.mounted && ModalRoute.isCurrentOf(row.context)==true) {
        (more?row.extra:row.main).requestFocus();
      } else if (list.hasClients) {
        void focusHeader() {
          if (closed || !route.isCurrent) return;
          final ctx=header.context;
          if (ctx!=null && ctx.mounted && ModalRoute.isCurrentOf(ctx)==true) header.requestFocus();
        }
        if (list.offset!=0) list.jumpTo(0);
        if (header.context!=null) {
          focusHeader();
        } else {
          // The final lazy row may have gone away. A jump at the top need
          // not schedule a frame, so explicitly give the header one to mount.
          WidgetsBinding.instance.addPostFrameCallback((_)=>focusHeader());
          WidgetsBinding.instance.scheduleFrame();
        }
      }
    });
  }
}

class _TvBackupEntry extends StatefulWidget {
  const _TvBackupEntry(this.owner,this.name,this.description,this.position,
    {required this.busy,required this.activate,super.key});
  final _BackupFocus owner;
  final String name,description;
  final int position;
  final bool busy;
  final Future<void> Function(bool more) activate;
  @override State<_TvBackupEntry> createState()=>_TvBackupEntryState();
}

class _TvBackupEntryState extends State<_TvBackupEntry> {
  final main=FocusNode(debugLabel:'预览备份'),extra=FocusNode(debugLabel:'更多备份操作');
  Timer? timer;
  LogicalKeyboardKey? down;
  bool showing=false;

  @override void initState() {
    super.initState();
    widget.owner.entries[widget.name]=this;
  }
  @override void didUpdateWidget(_TvBackupEntry old) {
    super.didUpdateWidget(old);
    if (old.name!=widget.name || old.owner!=widget.owner) {
      if (old.owner.entries[old.name]==this) old.owner.entries.remove(old.name);
      widget.owner.entries[widget.name]=this;
      _cancel();
    }
    if (widget.busy) _cancel();
  }

  @override void dispose() {
    _cancel();
    if (widget.owner.entries[widget.name]==this) widget.owner.entries.remove(widget.name);
    main.dispose();extra.dispose();
    super.dispose();
  }
  void _cancel() {
    timer?.cancel();
    timer=null;down=null;
  }

  Future<void> _run(bool more,{bool? returnToMore,LogicalKeyboardKey? held}) async {
    if (!mounted || showing || widget.busy) return;
    final route=ModalRoute.of(context);
    if (route==null || !route.isCurrent) return;
    _cancel();
    final scope=widget.owner,name=widget.name,at=widget.position;
    final right=returnToMore??extra.hasFocus;
    if (held!=null) scope.guardPress(held);
    showing=true;
    try { await widget.activate(more); }
    finally {
      showing=false;
      if (held!=null) scope.endPress();
      scope.restore(route,name,at,right);
    }
  }

  KeyEventResult _key(bool more,KeyEvent event) {
    final key=event.logicalKey;
    if (event is! KeyUpEvent && (key==LogicalKeyboardKey.arrowUp || key==LogicalKeyboardKey.arrowDown)) {
      _cancel();
      final step=key==LogicalKeyboardKey.arrowUp?-1:1;
      // Keep the column across variable-height rows. Let normal traversal
      // handle directory headers, folders and the edge of the lazy list.
      if (widget.owner.moveTo(widget.position+step,more)) return KeyEventResult.handled;
    }
    if (key==LogicalKeyboardKey.arrowRight && !more || key==LogicalKeyboardKey.arrowLeft && more) {
      if (event is KeyDownEvent) (more?main:extra).requestFocus();
      return KeyEventResult.handled;
    }
    if (key==LogicalKeyboardKey.contextMenu || key==LogicalKeyboardKey.keyM ||
        key.keyLabel.toLowerCase()=='settings') {
      if (event is KeyDownEvent && !event.synthesized) unawaited(_run(true,held:key));
      return KeyEventResult.handled;
    }
    if (!const [LogicalKeyboardKey.select,LogicalKeyboardKey.enter,
        LogicalKeyboardKey.numpadEnter,LogicalKeyboardKey.gameButtonA,
        LogicalKeyboardKey.space].contains(key)) return KeyEventResult.ignored;
    if (event is KeyDownEvent && !event.synthesized && !widget.busy && !showing) {
      _cancel();
      down=key;
      timer=Timer(const Duration(milliseconds:500),(){
        if (!mounted || down!=key || !(more?extra:main).hasFocus) return;
        unawaited(_run(true,held:key));
      });
    } else if (event is KeyUpEvent && down==key) {
      _cancel();
      if (!event.synthesized) unawaited(_run(more));
    }
    return KeyEventResult.handled;
  }

  Widget _cell(bool more) {
    final node=more?extra:main;
    const white=Color(0xfff3f6ff);
    return Actions(actions:<Type,Action<Intent>>{
      ActivateIntent:CallbackAction<ActivateIntent>(onInvoke:(_){unawaited(_run(more));return null;}),
    },child:Focus(focusNode:node,onKeyEvent:(_,event)=>_key(more,event),
      onFocusChange:(value) {
        if (!value) _cancel();
        if (!mounted) return;
        setState((){});
        if (value) WidgetsBinding.instance.addPostFrameCallback((_){
          if(mounted && node.hasFocus && ModalRoute.isCurrentOf(context)==true) {
            unawaited(Scrollable.ensureVisible(context,alignment:.55));
          }
        });
      },child:Semantics(button:true,enabled:!widget.busy,
        label:more?'更多操作 · '+widget.name:'预览备份 · '+widget.name,
        child:Material(color:node.hasFocus?const Color(0xff284b83):const Color(0xff1c2331),
          shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(10),side:BorderSide(
              width:2.5,color:node.hasFocus?white:Colors.transparent,strokeAlign:BorderSide.strokeAlignInside)),
          child:InkWell(canRequestFocus:false,onTap:widget.busy?null:()=>_run(more,returnToMore:more),
            onSecondaryTap:widget.busy?null:()=>_run(true,returnToMore:more),
            onLongPress:widget.busy?null:()=>_run(true,returnToMore:more),
            child:ConstrainedBox(constraints:const BoxConstraints(minHeight:68),child:more?
              const Center(child:Icon(Icons.more_horiz,color:white)):
              Padding(padding:const EdgeInsets.symmetric(vertical:11,horizontal:16),
                child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
                  Text(widget.name,maxLines:2,overflow:TextOverflow.ellipsis,
                    style:Theme.of(context).listTileTheme.titleTextStyle?.copyWith(color:white) ??
                        const TextStyle(color:white,fontSize:19)),
                  if (widget.description.isNotEmpty) Text(widget.description,
                    style:const TextStyle(color:Color(0xffb8c3d8),fontSize:16)),
                ]))))))));
  }

  @override Widget build(BuildContext context)=>Padding(padding:const EdgeInsets.symmetric(vertical:4),
    child:LayoutBuilder(builder:(context,box) {
      final narrow=box.maxWidth<340;
      return Row(children:[
        Expanded(child:_cell(false)),
        SizedBox(width:narrow?4:8),
        SizedBox(width:narrow?48:68,child:_cell(true)),
      ]);
    }));
}

// Deliberately session-local. Never derive this choice from backupContents
// or a previous protected upload. Restoring entries does not issue gifts.
class _InteractionBackupChoice extends StatelessWidget {
  const _InteractionBackupChoice(this.selected,this.change,{this.restoreCount,this.removed=0});
  final bool selected;
  final ValueChanged<bool>? change;
  final int? restoreCount;
  final int removed;

  @override
  Widget build(BuildContext context) {
    final count=restoreCount;
    final title=ClientWords.of(context,'本地互动记录')+(count==null || count==0?'':' · +$count');
    final details=[
      if (removed>0) ClientWords.of(context,'将移除本机最早的 {count} 条互动记录。',args:{'count':removed}),
      ClientWords.of(context,count==null
          ?'仅本次包含最近 2000 条记录，含本地弹幕正文和模拟礼物。请妥善保管备份。'
          :count==0?'没有新增内容':'只合并记录，保留最近 2000 条，不重放、不重复结算。'),
    ].join(' ');
    final callback=change;
    if (TelevisionSettings.active(context)) {
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        TelevisionSettings.row(title,()=>callback?.call(!selected),checked:selected,busy:callback==null),
        Padding(padding:const EdgeInsets.fromLTRB(14,0,14,10),child:Text(details)),
      ]);
    }
    if (count==null) return SwitchListTile.adaptive(
      contentPadding:EdgeInsets.zero,title:Text(title),subtitle:Text(details),
      value:selected,onChanged:callback);
    return CheckboxListTile(contentPadding:EdgeInsets.zero,title:Text(title),subtitle:Text(details),
        value:selected,onChanged:callback==null?null:(v)=>callback(v==true));
  }
}

class _RestoreChoice extends StatelessWidget {
  const _RestoreChoice({required this.title,required this.detail,required this.selected,required this.change});
  final String title,detail;
  final bool selected;
  final ValueChanged<bool>? change;

  @override
  Widget build(BuildContext context) {
    final callback=change;
    if (TelevisionSettings.active(context)) {
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        TelevisionSettings.row(title,()=>callback?.call(!selected),checked:selected,busy:callback==null),
        Padding(padding:const EdgeInsets.fromLTRB(14,0,14,10),child:Text(detail)),
      ]);
    }
    return CheckboxListTile(contentPadding:EdgeInsets.zero,title:Text(title),subtitle:Text(detail),
        value:selected,onChanged:callback==null?null:(v)=>callback(v==true));
  }
}

/// Room identities are available only when reading an older device archive.
/// A new export describes positions, appearance and rules, never the room list.
class _WallLayoutChoice extends StatelessWidget {
  const _WallLayoutChoice(this.selected,this.change,{this.restore,this.tv=false});
  final bool selected,tv;
  final ValueChanged<bool>? change;
  final PastActivity? restore;

  @override
  Widget build(BuildContext context) {
    final input=restore;
    String label(String key)=>ClientWords.of(context,key);
    final title=label(input==null?'本次包含多画面布局':tv?'恢复电视多画面布局':'恢复手机、平板与电脑布局');
    final details=<String>[];
    if (input==null) {
      details.add(label('含格子样式、轮播顺序与标签名。布局不含房间记录或设备标识。'));
    } else if (change==null) {
      details.add(label('本机已有布局或清空记录，保留本机选择。'));
    } else {
      if (!tv && input.rooms>0) {
        details.add(ClientWords.of(context,'旧布局有 {count} 个房间，打开多画面时再确认播放。',
            args:{'count':input.rooms}));
      }
      final count=input.rules(tv:tv);
      if (count>0) {
        details.add(ClientWords.of(context,'轮播规则 {count} 条。跳过缺失标签，恢复后手动启动。',
            args:{'count':count}));
      } else if (details.isEmpty) {
        details.add(label('恢复格子位置与显示样式。'));
      }
    }
    final body=details.join('\n');
    final callback=change;
    if (input==null && !TelevisionSettings.active(context)) {
      return SwitchListTile.adaptive(contentPadding:EdgeInsets.zero,title:Text(title),
          subtitle:Text(body),value:selected,onChanged:callback);
    }
    return _RestoreChoice(title:title,detail:body,selected:selected,change:callback);
  }
}

/// Private addresses are a per-export choice, separate from backupContents.
class _TvAttachmentSwitch extends StatelessWidget {
  const _TvAttachmentSwitch(this.enabled,this.select,{this.remote=false,this.encrypted=false});
  final bool enabled,remote,encrypted;
  final ValueChanged<bool>? select;
  @override
  Widget build(BuildContext context) {
    final description=encrypted
        ? '本次包含自建列表、频道、收藏、节目源和匹配关系。文件将加密，请妥善保存独立备份口令。'
        : remote
        ? '本次上传包含频道、收藏、节目源和匹配关系。播放地址可能含私人参数，请确认云盘可信。'
        : '包含自建列表、频道、收藏、节目源和匹配关系。文件未加密，播放地址可能含私人参数，请妥善保管。';
    if (TelevisionSettings.active(context)) {
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        TelevisionSettings.row('本次包含网络电视',()=>select?.call(!enabled),
            checked:enabled,busy:select==null,translate:true),
        Text(description),
      ]);
    }
    return SwitchListTile.adaptive(contentPadding:EdgeInsets.zero,value:enabled,
        title:const AstraText('本次包含网络电视'),subtitle:Text(description),onChanged:select);
  }
}

class _TvRestoreChoice extends StatelessWidget {
  const _TvRestoreChoice(this.data,this.existing,this.enabled,this.select,{this.only=false,required this.renamed});
  final bool only;
  final TvTransfer data;
  final int existing,renamed;
  final bool enabled;
  final ValueChanged<bool> select;
  @override
  Widget build(BuildContext context) {
    final title='导入网络电视 · '+data.playlists.toString()+' 个列表，'+data.channels.toString()+' 个频道';
    final description=[
      '收藏 '+data.favorites.toString()+' 个，节目源 '+data.sources.toString()+' 个，匹配 '+data.mappings.toString()+' 条。',
      if (data.programmes>0) '已有节目 '+data.programmes.toString()+' 条。',
      if (data.localPending>0) ClientWords.of(context,
          '本地节目源 {count} 个。若本机缺少节目，请按节目源列表中的名称重新导入 XMLTV 文件。',args:{'count':data.localPending}),
      if (data.pending>0) data.pending.toString()+' 个节目源需在导入后手动刷新。',
      if (existing>0) '本机已有 '+existing.toString()+' 个同标识列表，合并时保留本机内容。',
      if (renamed>0) ClientWords.of(context,'合并时，{count} 个同名列表或节目源会加上序号。',args:{'count':renamed}),
      if (data.skipped>0) ClientWords.of(context,'有 {count} 条网络电视记录缺失、重复或无效，只能合并。',args:{'count':data.skipped}),
      '可能含私人地址。默认只合并新增内容，订阅同步暂停。忽略本机路径和认证请求头。',
    ].join('\n');
    if (only) return ListTile(contentPadding:EdgeInsets.zero,title:Text(title),subtitle:Text(description));
    if (TelevisionSettings.active(context)) {
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        TelevisionSettings.row('导入网络电视',()=>select(!enabled),checked:enabled,translate:true),
        Text(data.playlists.toString()+' 个列表，'+data.channels.toString()+' 个频道'),
        Text(description),
      ]);
    }
    return CheckboxListTile(contentPadding:EdgeInsets.zero,title:Text(title),subtitle:Text(description),
        value:enabled,onChanged:(value)=>select(value==true));
  }
}
