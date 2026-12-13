part of '../astra_presentation.dart';

String _historyLimitLabel(Library store) {
  final n=preferenceRules['historyLimit']!.normalize(store.preference('historyLimit')) as int;
  return n==0?'不限制':'最近 '+n.toString()+' 个房间';
}

Future<bool> _historyCapacity(BuildContext context,Services s) async {
  final store=s.library;
  if (store is! WatchJournal) return false;
  final journal=store as WatchJournal;
  final limit=preferenceRules['historyLimit']!.normalize(store.preference('historyLimit')) as int;
  const presets=[0,50,100,500];
  final selected=await _systemChoice(context,s.televisionLayout,'历史保留数量',
      ['不限','最近 50 间','最近 100 间','最近 500 间','自定义数量'],
      selected:presets.contains(limit)?presets.indexOf(limit):4,
      info:'当前'+_historyLimitLabel(store)+'。仅影响观看历史，不清理本地观看事件。');
  if(!context.mounted || selected==null) return false;
  final int cap;
  if(selected<presets.length) {
    cap=presets[selected];
  } else {
    final text=await _TvEditor.of(s).askFor(context,s,'保留最近观看的房间','0 表示不限制',
        initial:limit.toString(),limit:12);
    if (!context.mounted || text==null) return false;
    final n=int.tryParse(text.trim());
    if(n==null || n<0) { notice(context,'请输入非负整数');return false; }
    cap=n;
  }
  if(cap==limit) return false;
  final List<String> removed;
  try {
    removed=cap==0?const []:journal.recentVisits().skip(cap).map((v)=>v.room.id.key).toList();
  } catch (_) {notice(context,'读取观看历史失败');return false;}
  final excess=removed.length;
  if (excess>0 && await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
    scrollable:true,title:const Text('缩小观看历史上限？'),
    content:Text('将保留最近 '+cap.toString()+' 个房间，移除列表中更早的 '+excess.toString()+' 条记录。观看统计和关注不受影响。'),
    actions:[
      TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
      FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('保留最近记录')),
    ]))!=true) return false;
  if (!context.mounted) return false;
  try {journal.historyCapacity(cap,expectedRemoved:removed);}
  on FormatException catch(e) {notice(context,e.message);return false;}
  catch (_) {notice(context,ClientWords.of(context,'保存失败'));return false;}
  return true;
}

Future<void> _cachePage(BuildContext context,Services services,VoidCallback schedule) async {
  final pool=services.covers;
  if (pool is! ManagedCovers) return;
  await Navigator.push(context,MaterialPageRoute<void>(
    builder:(_)=>_CacheSettings(pool,services.library,services.televisionLayout,schedule)));
}

Future<bool> _askClearImages(BuildContext context) async {
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      scrollable:true,title:const Text('清理图片缓存？'),
      content:const Text('清理内存中的可回收图片和本机缓存的封面及头像。录制文件、音乐、壁纸、备份与观看记录不受影响。'),
      actions:[
        TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const AstraText('清除')),
      ]));
  return ok==true;
}

class _DiskSize extends StatefulWidget {
  const _DiskSize(this.pool,{super.key});
  final ManagedCovers pool;
  @override
  State<_DiskSize> createState()=>_DiskSizeState();
}

class _DiskSizeState extends State<_DiskSize> {
  late final measured=widget.pool.usage();
  @override
  Widget build(BuildContext context)=>FutureBuilder<ImageStorage>(future:measured,builder:(ctx,result) {
    final data=result.data;
    final text=result.hasError?'统计失败':data==null?'统计中':!data.available?'目录不可用':
        (data.bytes/1048576).toStringAsFixed(1)+' MiB';
    return ConstrainedBox(constraints:BoxConstraints(maxWidth:MediaQuery.sizeOf(context).width*.26),
      child:Text(text,overflow:TextOverflow.ellipsis,maxLines:1));
  });
}

extension _ManageImages on _ClientState {
  List<Widget> _cacheActions(BuildContext ctx,ManagedCovers pool) {
    final palette=Theme.of(ctx).colorScheme;
    return [
      ListTile(leading:const Icon(Icons.storage),title:const AstraText('当前缓存大小'),
        subtitle:const Text('磁盘图片、内存图片与封面刷新间隔'),
        trailing:_DiskSize(pool,key:ValueKey(_sizeVersion)),
        onTap:() async {
          await _cachePage(ctx,s,_scheduleCovers);
          if (mounted) setState(()=>_sizeVersion++);
        }),
      ListTile(leading:const Icon(Icons.refresh),title:const AstraText('刷新直播缩略图'),
        subtitle:const Text('重新获取可见直播封面'),
        onTap:(){
          pool.refreshVisible(manual:true);
          notice(ctx,'返回直播列表后更新可见封面');
        }),
      ListTile(leading:Icon(Icons.delete_outline,color:palette.error),
        title:AstraText('清理图片缓存',style:TextStyle(color:palette.error)),
        subtitle:const Text('保留关注、备份和录制文件'),
        enabled:!_removingImages,
        onTap:() async {
          if (_removingImages || !await _askClearImages(ctx) || !mounted || !ctx.mounted) return;
          setState(()=>_removingImages=true);
          try {
            PaintingBinding.instance.imageCache.clear();
            final result=await pool.usage(clear:true);
            if (ctx.mounted) notice(ctx,!result.available?'内存已清理，磁盘目录不可用':
                result.files==0?'图片缓存已清理':'部分缓存仍在使用，稍后可重试');
          } catch (_) {
            if (ctx.mounted) notice(ctx,'清理失败，请检查缓存目录');
          } finally {
            if (mounted) setState((){_removingImages=false;_sizeVersion++;});
          }
        }),
    ];
  }
}

class _CacheSettings extends StatefulWidget {
  const _CacheSettings(this.covers,this.store,this.tv,this.schedule);
  final ManagedCovers covers;
  final Library store;
  final bool tv;
  final VoidCallback schedule;
  @override
  State<_CacheSettings> createState()=>_CacheSettingsState();
}

class _CacheSettingsState extends State<_CacheSettings> {
  ImageStorage? usage;
  String hint='';
  bool busy=false;
  Library get store=>widget.store;
  @override
  void initState() {
    super.initState();
    unawaited(_measure());
  }

  String _size(int size) {
    if (size<1024) return size.toString()+' B';
    if (size<1048576) return (size/1024).toStringAsFixed(1)+' KiB';
    return (size/1048576).toStringAsFixed(1)+' MiB';
  }

  Future<void> _measure({bool clear=false}) async {
    if (busy) return;
    setState(() {busy=true;hint='';});
    try {
      if (clear) PaintingBinding.instance.imageCache.clear();
      final result=await widget.covers.usage(clear:clear);
      if (!mounted) return;
      usage=result;
      if (clear) {
        hint=!result.available?'已清理内存，磁盘缓存暂时不可用':result.files>0?
            '部分文件正在使用或无法移除，稍后可重试':'已清理图片缓存，当前页面图片会按需重新载入';
      }
    } catch (_) {
      hint='暂时读不到图片缓存，请稍后重试';
    } finally {
      if (mounted) setState(()=>busy=false);
    }
  }

  Future<void> _clear() async {
    if (busy) return;
    final ok=await _askClearImages(context);
    if (ok==true && mounted) await _measure(clear:true);
  }

  void _save(String key,Object value) {
    try {
      store.setPreference(key,value);
      widget.schedule();
      setState((){});
    } catch (_) {notice(context,'刷新设置保存失败');}
  }

  @override
  Widget build(BuildContext context) {
    final pool=widget.covers;
    final tv=widget.tv;
    final entry=usage;
    final interval=preferenceRules['thumbnailRefreshInterval']!.normalize(
        store.preference('thumbnailRefreshInterval')) as int;
    final enabled=store.preference('autoRefreshThumbnails')==true;
    final disk=entry==null?'正在统计':entry.available?
        _size(entry.bytes)+' · '+entry.files.toString()+' 张':'目录不可用';
    return _systemPanel(context,tv,'图片缓存与刷新',[
      _systemLine(tv,'磁盘缓存',()=>_measure(),value:disk,first:true,icon:Icons.storage),
      _systemLine(tv,'内存图片',()=>_measure(),icon:Icons.memory,
        value:entry==null?'正在统计':_size(entry.memory)+' · '+entry.count.toString()+' 张'),
      if (busy) const LinearProgressIndicator(),
      if (hint.isNotEmpty) Padding(padding:const EdgeInsets.all(12),
        child:Semantics(liveRegion:true,child:Text(hint))),
      _systemLine(tv,'清理图片缓存',_clear,icon:Icons.cleaning_services_outlined),
      _systemLine(tv,'立即更新直播封面',(){
        if (busy) return;
        pool.refreshVisible(manual:true);
        setState(()=>hint='返回直播列表后更新可见封面');
      },icon:Icons.refresh),
      const Divider(),
      _systemLine(tv,'自动更新可见的直播封面',()=>_save('autoRefreshThumbnails',!enabled),
          toggle:enabled,icon:Icons.autorenew),
      _systemLine(tv,'封面刷新间隔',() async {
        final value=await ask(context,'封面刷新间隔','5 至 360 分钟',initial:interval.toString());
        if (!mounted || value==null) return;
        final n=int.tryParse(value);
        if (n==null || n<5 || n>360) {notice(context,'请输入 5 至 360 的整数');return;}
        _save('thumbnailRefreshInterval',n);
      },icon:Icons.timer_outlined,value:interval.toString()+' 分钟'),
    ]);
  }
}
