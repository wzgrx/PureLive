part of '../astra_presentation.dart';

Future<void> _olderRecordings(BuildContext context,Services services) async {
  if (services.recorder.older==null || services.recorder.importing) return;
  await Navigator.of(context).push<void>(MaterialPageRoute<void>(
    builder:(_)=>_OldRecordingPage(services.recorder,services.televisionLayout,services.matchRecordingPositions)));
}

class _OldRecordingPage extends StatefulWidget {
  const _OldRecordingPage(this.jobs,this.tv,this.match);
  final Future<Map<int,int>?> Function(BuildContext,RecordingSelection)? match;
  final Recorder jobs;
  final bool tv;
  @override State<_OldRecordingPage> createState()=>_OldRecordingPageState();
}

class _OldRecordingPageState extends State<_OldRecordingPage> {
  final selection=<int>{};
  final scroll=ScrollController();
  int revision=0,complete=0,transferred=0,bytes=0;
  bool scanning=false,copying=false,confirming=false,stop=false;
  String? status;
  bool matching=false,keepPositions=false;
  Map<int,int> positions=const {};
  void _forgetPositions() {
    keepPositions=false;
    positions=const {};
  }

  Future<void> _match(RecordingSelection plan) async {
    final read=widget.match;
    if (read==null || scanning || matching || copying || confirming ||
        !identical(plan,snapshot) || plan.positionKeys.isEmpty) return;
    final ticket=++revision;
    final previous=status;
    bool valid()=>mounted && ticket==revision && identical(plan,snapshot);
    setState(() {
      matching=true;
      keepPositions=false;
      status=null;
    });
    try {
      final found=await read(context,plan);
      if (!valid()) return;
      // Dismissing the selector keeps the last preview, but never its
      // permission to copy. A rejected replacement invalidates the old one.
      if (found==null) {status=previous;return;}
      positions=Map<int,int>.unmodifiable(found);
      if (found.isEmpty) status='没有匹配到旧录制进度';
    } catch (_) {
      if (valid()) {
        _forgetPositions();
        status='请检查所选的旧版数据库';
      }
    } finally {
      if (valid()) setState(()=>matching=false);
    }
  }
  RecordingSelection? snapshot;
  Recorder get jobs=>widget.jobs;
  bool get tv=>widget.tv;

  @override void initState() {
    super.initState();
    unawaited(_scan(false));
  }
  @override void dispose() {
    revision++;
    stop=true;
    scroll.dispose();
    super.dispose();
  }

  Future<void> _scan(bool browse) async {
    if (copying || scanning || matching || confirming || !mounted) return;
    final ticket=++revision;
    bool cancelled()=>!mounted || ticket!=revision;
    final previous=status;
    if (scroll.hasClients) scroll.jumpTo(0);
    setState((){scanning=true;status=null;});
    try {
      final result=await jobs.older?.olderRecordings(browse:browse,cancelled:cancelled);
      if (cancelled()) return;
      if (result==null) {status=previous;return;}
      snapshot=result;
      _forgetPositions();
      selection.clear();
      bytes=0;
    } catch (error) {
      if (!cancelled()) {
        // A failed replacement scan must not leave selectable rows from
        // another directory under the error for the requested one.
        snapshot=null;
        _forgetPositions();
        selection.clear();
        bytes=0;
        status=error is Failure?error.description:'暂时读不到该目录，请确认所选位置和读取权限。';
      }
    } finally {
      if (!cancelled()) setState(()=>scanning=false);
    }
  }

  void _toggle(int i,int ticket) {
    if (scanning || matching || copying || confirming || ticket!=revision || snapshot==null || i>=snapshot!.files.length) return;
    final size=snapshot!.files[i].bytes;
    setState((){
      if (selection.add(i)) {bytes+=size;} else {selection.remove(i);bytes-=size;}
    });
  }

  void _toggleAll(RecordingSelection plan) {
    if (!identical(plan,snapshot) || scanning || matching || copying || confirming) return;
    final clear=selection.length==plan.files.length;
    setState((){
      selection.clear();
      bytes=0;
      if (!clear) {
        for (final (i,item) in plan.files.indexed) {
          selection.add(i);
          bytes+=item.bytes;
        }
      }
    });
  }

  Future<void> _copy() async {
    final plan=snapshot;
    if (plan==null || selection.isEmpty || copying || scanning || matching || confirming || jobs.importing) return;
    final ticket=revision;
    final picked=Set<int>.unmodifiable(selection);
    final marks=<int,int>{
      if (keepPositions) for (final entry in positions.entries)
        if (picked.contains(entry.key)) entry.key:entry.value,
    };
    final cleanup=jobs.cleanupAllowed;
    final limit=cleanup?jobs.policy.number('maxCacheMB'):null;
    final summary=[
      ClientWords.of(context,'已选择 {count} 份',args:{'count':picked.length}),_bytes(bytes),
      if (marks.isNotEmpty) ClientWords.of(context,'带入 {count} 个续播点',args:{'count':marks.length}),
    ].join(' · ');
    confirming=true;
    final int? decision;
    try {
      decision=await _systemChoice(context,tv,ClientWords.of(context,'复制到当前录制库？'),
        [ClientWords.of(context,'取消'),ClientWords.of(context,'复制')],
        info:[
          summary,plan.destination,ClientWords.of(context,'保留来源文件。同名 XML 可能包含昵称和消息。'),
          if (limit!=null) ClientWords.of(context,'已开启自动清理，上限 {limit} MiB',args:{'limit':limit}),
        ].join('\n'));
    } finally {
      confirming=false;
    }
    if (decision!=1 || !mounted || ticket!=revision || !identical(plan,snapshot) || copying ||
        ModalRoute.isCurrentOf(context)!=true) return;
    if (jobs.storage?.folderPath!=plan.destination || jobs.cleanupAllowed!=cleanup || jobs.importing ||
        limit!=null && jobs.policy.number('maxCacheMB')!=limit) {
      notice(context,ClientWords.of(context,'所选文件或录制目录已变化，请重新预览'));
      return;
    }
    if (scroll.hasClients) scroll.jumpTo(0);
    setState((){
      copying=true;
      complete=0;
      transferred=0;
      status=null;
      stop=false;
    });
    try {
      final result=await jobs.importRecordings(plan,picked,(ready,total,n){
        if (mounted && ticket==revision && !stop && total==picked.length) {
          setState((){complete=ready;transferred=n;});
        }
      },()=>stop || !mounted,positions:marks);
      if (!mounted) return;
      final summary=[
        if (result.cancelled) ClientWords.of(context,'已停止'),
        ClientWords.of(context,'已导入 {count} 份',args:{'count':result.copied}),
        if (result.positions>0) ClientWords.of(context,'已保存 {count} 个续播点',args:{'count':result.positions}),
        if (result.missedPositions>0) ClientWords.of(context,'{count} 个续播点未写入，文件已保留',
            args:{'count':result.missedPositions}),
        if (result.skipped>0) ClientWords.of(context,'已跳过 {count} 项',args:{'count':result.skipped}),
        if (result.failed>0) ClientWords.of(context,'{count} 份导入失败，请检查空间和原文件',
            args:{'count':result.failed}),
      ].join(' · ');
      if (!result.cancelled && result.failed==0 && ModalRoute.isCurrentOf(context)==true) {
        notice(context,summary);
        Navigator.pop(context);
        return;
      }
      setState((){
        status=summary+' · '+ClientWords.of(context,'重新扫描后可继续。');
        snapshot=null;
        _forgetPositions();
        selection.clear();
        bytes=0;
      });
    } catch (error) {
      if (mounted) status=error is Failure?error.description:'导入中断，请确认剩余空间后重新扫描。';
    } finally {
      if (mounted) setState(()=>copying=false);
    }
  }

  void _stop() {
    if (copying && !stop) setState(()=>stop=true);
    if (matching) {
      setState(() {revision++;matching=false;});
      return;
    }
    if (scanning) setState((){
      revision++;
      scanning=false;
      status=snapshot==null?'已停止':'已停止扫描，保留原选择';
    });
  }

  Widget _choice(int index,OlderClip item) {
    final chosen=selection.contains(index);
    final size=[
      _bytes(item.bytes),if (item.transcript) 'XML',
      if (positions[index] case final ms?) ClientWords.of(context,'上次看到 {time}',
        args:{'time':_duration(Duration(milliseconds:ms))}),
    ].join(' · ');
    final detail=item.location+'\n'+item.modified.toLocal().toString().split('.').first+' · '+size;
    final ticket=revision;
    final key=ValueKey(('older-recording',ticket,index));
    if (tv) return Semantics(key:key,checked:chosen,child:_TvRow(item.label,()=>_toggle(index,ticket),selected:chosen,icon:chosen?
        Icons.check_circle:Icons.circle_outlined,value:size,held:()=>_systemChoice(context,true,
          item.label,['返回'],info:detail)));
    return CheckboxListTile(key:key,value:chosen,onChanged:(_)=>_toggle(index,ticket),
        controlAffinity:ListTileControlAffinity.leading,
        title:Text(item.label,maxLines:2,overflow:TextOverflow.ellipsis),
        subtitle:Text(detail,maxLines:3,overflow:TextOverflow.ellipsis));
  }

  @override Widget build(BuildContext context) {
    final plan=snapshot;
    final rows=plan?.files??const <OlderClip>[];
    final busy=scanning||matching||copying;
    final count=selection.length;
    final caption=matching?ClientWords.of(context,'正在读取…'):copying && stop?ClientWords.of(context,'正在停止导入…'):copying?
        ClientWords.of(context,'已处理 {current} / {total} 份',args:{'current':complete,'total':count}):
        ClientWords.of(context,'正在查找旧版录制…');
    final content=Align(alignment:Alignment.topCenter,child:ConstrainedBox(
      constraints:const BoxConstraints(maxWidth:850),
      child:Column(children:[
        Expanded(child:CustomScrollView(controller:scroll,slivers:[
          SliverToBoxAdapter(child:Padding(padding:const EdgeInsets.fromLTRB(16,10,16,10),
            child:Text([
              ClientWords.of(context,'只复制勾选的已完成录制及同名弹幕。原文件保留，跳过分段和合并中的文件。'),
              if (tv) ClientWords.of(context,'长按文件可查看来源。'),
            ].join(' ')))),
          if (status case final message?)
            SliverToBoxAdapter(child:Semantics(liveRegion:true,child:Padding(
              padding:const EdgeInsets.all(16),child:Text(ClientWords.of(context,message))))),
          if (busy) SliverToBoxAdapter(child:Padding(padding:const EdgeInsets.all(20),
            child:Column(children:[
              Semantics(liveRegion:true,child:Text(caption)),
              const SizedBox(height:14),
              LinearProgressIndicator(key:const ValueKey('record-import-progress'),
                value:copying && count>0 && bytes>0?
                    math.max(complete/count,transferred/bytes).clamp(0.0,1.0).toDouble():null),
              if (copying) Text(_bytes(transferred)+' / '+_bytes(bytes)),
            ])))
          else ...[
            SliverToBoxAdapter(child:Column(children:[
              _systemLine(tv,'扫描旧版默认目录',()=>_scan(false),icon:AstraIcons.refresh,first:true),
              if (jobs.older?.canBrowseOlder==true)
                _systemLine(tv,'选择其他录制目录',()=>_scan(true),icon:Icons.folder_open_outlined),
              if (plan!=null && widget.match!=null && plan.positionKeys.isNotEmpty)
                _systemLine(tv,'从旧版数据库匹配续播点',()=>_match(plan),icon:Icons.history),
              if (plan!=null && positions.isNotEmpty) ...[
                _systemLine(tv,'复制时带入匹配的续播点',(){
                  if (mounted && !confirming && identical(plan,snapshot)) {
                    setState(()=>keepPositions=!keepPositions);
                  }
                },toggle:keepPositions),
                Padding(padding:const EdgeInsets.symmetric(horizontal:16,vertical:6),
                  child:AstraText('按原路径匹配到 {count} 条，请先核对时间。不会覆盖已有进度。',
                    args:{'count':positions.length},style:tv?_tvMenuDetail(context):Theme.of(context).textTheme.bodySmall)),
              ],
              if (plan!=null && rows.isNotEmpty)
                _systemLine(tv,count==rows.length?'取消全选':'全选',()=>_toggleAll(plan),
                  value:ClientWords.of(context,'已选择 {count} 份',args:{'count':count}),
                  icon:Icons.select_all),
              if (plan!=null)
                Padding(padding:const EdgeInsets.all(12),child:Text([
                  rows.isEmpty?ClientWords.of(context,'没有发现待导入的录制'):
                      ClientWords.of(context,'可导入 {count} 份',args:{'count':rows.length}),
                  if (plan.skipped>0) ClientWords.of(context,'已跳过 {count} 项',args:{'count':plan.skipped}),
                  if (plan.remaining) ClientWords.of(context,'目录较大，请分批导入或选择子目录'),
                ].join(' · '))),
            ])),
            SliverList.builder(itemCount:rows.length,itemBuilder:(ctx,i)=>_choice(i,rows[i])),
          ],
        ])),
        if (busy || count>0)
          ConstrainedBox(constraints:BoxConstraints(maxHeight:MediaQuery.sizeOf(context).height*.4),
            child:SingleChildScrollView(primary:false,child:copying?
              _systemLine(tv,'停止复制，保留已完成项目',_stop,first:true):scanning || matching?
              _systemLine(tv,'取消',_stop,first:true):
              _systemLine(tv,ClientWords.of(context,'导入所选录制')+' · '+count.toString(),_copy,
                  value:_bytes(bytes),icon:Icons.file_download_outlined,translate:false))),
      ])));
    return PopScope(canPop:!copying,onPopInvokedWithResult:(popped,_) {
      if (!popped) _stop();
    },child:tv?_TvLayout('导入旧版录制',content,translate:true):
        Scaffold(appBar:AppBar(title:const AstraText('导入旧版录制')),body:SafeArea(child:content)));
  }
}
