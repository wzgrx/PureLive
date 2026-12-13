part of '../astra_presentation.dart';

const _states = {
  RecordPhase.idle: '已暂停',
  RecordPhase.waiting: '待开播',
  RecordPhase.starting: '正在连接',
  RecordPhase.recording: '录制中',
  RecordPhase.stopping: '正在保存',
  RecordPhase.saved: '已保存',
  RecordPhase.failed: '异常',
};

String _bytes(int size) => size >= 1073741824
    ? (size / 1073741824).toStringAsFixed(2) + ' GB'
    : (size / 1048576).toStringAsFixed(1) + ' MB';
String _duration(Duration d) => [
  d.inHours,
  d.inMinutes.remainder(60),
  d.inSeconds.remainder(60),
].map((n) => n.toString().padLeft(2, '0')).join(':');

Future<void> _requestRecording(Services services,Room room,WatchSession session) {
  final live=session.room?.id==room.id?session.info:null;
  final index=session.selected;
  return services.recorder.start(room,playback:live,
      selected:live==null || index<0 || index>=live.lines.length?null:live.lines[index]);
}

class _RecordAction extends StatelessWidget {
  const _RecordAction(this.services,this.session,{this.row=false,this.toolbar=false,this.bound});
  final Room? bound;
  final bool toolbar;
  final Services services;
  final WatchSession session;
  final bool row;
  @override
  Widget build(BuildContext context) {
    final recorder = services.recorder;
    final room=bound??session.room;
    if (!recorder.owner || room == null || room.link?.scheme == 'file')
      return const SizedBox.shrink();
    return StreamBuilder<void>(
      stream: recorder.changes,
      builder: (ctx, _) {
        final t = recorder[room.id];
        final active=t!=null && t.cancellable;
        final text=t?.queued==true?'取消排队':active && t?.running!=true?'取消重试':active?'停止录制':'开始录制';
        void run() {
          if (t!=null && t.cancellable) {
            recorder.stop(t);
          } else {
            unawaited(_requestRecording(services,room,session));
          }
        }

        final icon = Icon(
          active ? Icons.stop_circle : Icons.fiber_manual_record_outlined,
          color: active
              ? const Color(0xffff5656)
              : row || toolbar
              ? null
              : Colors.white,
        );
        if (row)
          return Column(
            children: [
              ListTile(
                leading: icon,
                title: Text(text),
                subtitle: t != null ? Text(t.note ?? _states[t.phase]!) : null,
                onTap:t?.phase==RecordPhase.stopping?null:run,
              ),
              ListTile(title:const Text('本房间录制参数'),
                leading:const Icon(Icons.tune),onTap:()=>_taskOptions(ctx,services,room)),
              if (!['direct', 'iptv'].contains(room.id.source))
                SwitchListTile(
                  title: const Text('开播自动录制'),
                  value: t?.automatic ?? false,
                  onChanged: (v) => recorder.automatic(room, v),
                ),
            ],
          );
        void show() {
          if(session.room?.id!=room.id || !ctx.mounted) return;
          unawaited(showModalBottomSheet<void>(context:ctx,useSafeArea:true,showDragHandle:true,
              isScrollControlled:true,builder:(_)=>SingleChildScrollView(child:Column(
                mainAxisSize:MainAxisSize.min,children:[
                  ListTile(title:Text(room.name,maxLines:1,overflow:TextOverflow.ellipsis),
                    subtitle:Text(room.title,maxLines:1,overflow:TextOverflow.ellipsis)),
                  _RecordAction(services,session,row:true,bound:room),
                ]))));
        }
        return GestureDetector(onSecondaryTap:show,child:IconButton(
            tooltip:toolbar?text+' · '+room.name:text,onLongPress:show,
            onPressed:t?.phase==RecordPhase.stopping?null:run,icon:icon));
      },
    );
  }
}

Future<void> _recordSettings(BuildContext context, Services s) async {
  await showModalBottomSheet<void>(context:context,useSafeArea:true,
    showDragHandle:true,isScrollControlled:true,builder:(_)=>_recordOptions(s));
}

Future<void> _openRecordOptions(BuildContext ctx,Services s,{String? target}) =>
    Navigator.push<void>(ctx,MaterialPageRoute<void>(builder:(_)=>Scaffold(
      appBar:AppBar(title:const AstraText('录制设置')),body:SafeArea(child:_recordOptions(s,target:target)))));

Future<void> _confirmCleanup(BuildContext context,Recorder jobs) async {
  try {
    final plan=await jobs.previewCleanup();
    if(!context.mounted) return;
    if(plan==null) { notice(context,'录制目录正忙，请稍后重试'); return; }
    if(plan.count==0) { notice(context,'当前目录没有可清理的已完成录制'); return; }
    final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      scrollable:true,title:Text('永久删除 '+plan.count.toString()+' 份录制？'),
      content:Text('预计释放 '+_bytes(plan.bytes)+'。将删除当前目录中已完成的原片、转封装文件和对应弹幕，包括最近一场。'
          '正在使用、等待转换和未完成的文件会保留。此操作不可撤销。\n\n'+plan.folder),
      actions:[
        TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx,false),child:const Text('取消')),
        FilledButton(style:FilledButton.styleFrom(backgroundColor:Theme.of(ctx).colorScheme.error,
            foregroundColor:Theme.of(ctx).colorScheme.onError),
            onPressed:()=>Navigator.pop(ctx,true),child:const Text('永久删除')),
      ]));
    if(confirmed!=true || !context.mounted) return;
    final count=await plan.apply();
    if(context.mounted) notice(context,'已清理 '+count.toString()+' 份'+
        (count==plan.count?'':'，已跳过 '+(plan.count-count).toString()+' 份，请检查文件状态'));
  } catch (_) {
    if(context.mounted) notice(context,'清理未完成，请检查目录状态和写入权限');
  }
}

Widget _recordOptions(Services s,{String? target}) {
  final store=s.library;
  final jobs=s.recorder;
  if (!jobs.owner) return const Center(child:Text('录制设置由主窗口管理'));
  final rules=jobs.policy;
  bool cleaning=false;
  final tv=s.televisionLayout;
  return StatefulBuilder(builder:(context,draw) {
    void set(String key,Object value) {
      if(!context.mounted) return;
      final local=preferenceRules[key]?.client??key;
      try {
        store.setPreference(local,value);
        jobs.optionsChanged(key);
        draw((){});
      } catch (_) { notice(context,'设置保存失败，请检查磁盘空间'); }
    }
    bool on(String key)=>preferenceRules.containsKey(key)?rules.enabled(key):store.preference(key)==true;
    Widget mark(String key,Widget control) {
      if(key!=target) return control;
      final hint=switch(key) {
        'max_retry_count' || 'retry_delay' when !rules.retry=>'开启「断线后自动重连」后生效。',
        'live_check_interval' when !rules.polling=>'开启「开播检测」后生效。',
        'recordDanmakuGifts' when !on('recorder_record_danmaku')=>'开启「同时保存弹幕」后生效。',
        'enable_backoff' || 'max_check_interval' when !rules.retry && !rules.polling=>
            '先开启重连或开播检测，再开启逐步延长等待。',
        'max_check_interval' when !rules.enabled('enable_backoff')=>'开启「逐步延长等待」后生效。',
        'maxCacheMB' when !jobs.cleanupAllowed=>'开启自动清理后生效。修改容量不会自动授权删除。',
        _=>null,
      };
      return _SettingTarget(key:ValueKey(key),hint:hint,child:control);
    }
    Widget toggle(String title,String key) {
      final value=on(key);
      return mark(key,_systemLine(tv,title,()=>set(key,!value),toggle:value));
    }
    Widget options(String title,String key,List<int> values,String suffix) {
      final raw=store.preference(key);
      final current=preferenceRules.containsKey(key)?rules.number(key):raw is int?raw:0;
      final choices={current,...values}.toList()..sort();
      String label(int n)=>n==0?'不限':n.toString()+suffix;
      return mark(key,_systemLine(tv,title,() async {
        final pick=await _systemChoice(context,tv,title,choices.map(label).toList(),
            selected:choices.indexOf(current));
        if(pick!=null) set(key,choices[pick]);
      },value:label(current)));
    }
    Widget section(String label)=>Padding(padding:const EdgeInsets.fromLTRB(16,18,16,6),
        child:Text(label,style:Theme.of(context).textTheme.titleSmall?.copyWith(
          color:tv?_tvSoft:Theme.of(context).colorScheme.primary)));
    final storage=jobs.storage;
    Future<void> directory() async {
      if(storage==null) return;
      final picked=await _systemChoice(context,tv,'录制目录',[
        if(storage.canChooseFolder) '选择上级文件夹',
        if(storage.canChooseFolder) '恢复应用默认目录',
        '复制当前路径',
      ],info:storage.folderPath+'\n原有录制留在原处。移动设备可从已保存文件中导出。');
      if(picked==null || !context.mounted) return;
      if(!storage.canChooseFolder || picked==2) {
        await Clipboard.setData(ClipboardData(text:storage.folderPath));
        if(context.mounted) notice(context,'已复制录制目录');
        return;
      }
      try {
        final old=storage.folderPath;
        if(!await storage.changeFolder(reset:picked==1)) return;
        if(old!=storage.folderPath) {
          store.setPreference('recordCleanupConsent',null);
          store.setPreference('enableCacheLimit',false);
        }
        jobs.optionsChanged('recordSavePath');
        await jobs.refresh();
        if(context.mounted) draw((){});
      } catch (e) {
        if(context.mounted) notice(context,e is Failure?e.description:'目录不可用，请检查写入权限');
      }
    }
    Future<void> retention() async {
      if(storage==null) return;
      if(jobs.cleanupAllowed) {
        store.setPreference('recordCleanupConsent',null);
        set('enableCacheLimit',false);
        return;
      }
      final root=storage.folderPath;
      final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
        scrollable:true,title:const Text('开启自动清理旧录制？'),
        content:Text('录制超过 '+rules.number('maxCacheMB').toString()+' MiB 后，将从最早完成的录制开始永久删除，'
          '包括原片、转封装文件和对应弹幕。最新一场、中断文件和正在使用的录制会保留。\n\n仅限此目录\n'+root),
        actions:[
          TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx,false),child:const AstraText('取消')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('开启自动清理')),
        ]));
      if(!context.mounted || yes!=true || root!=storage.folderPath) return;
      store.setPreference('recordCleanupConsent',root);
      set('enableCacheLimit',true);
    }
    Future<void> budget() async {
      final old=rules.number('maxCacheMB');
      var value=old.toString();
      int revision=0;
      final result=await showDialog<int>(context:context,builder:(ctx)=>StatefulBuilder(
        builder:(ctx,update) {
          final next=int.tryParse(value.trim());
          final valid=next!=null && next>0 && next<=1048576;
          return AlertDialog(scrollable:true,title:const Text('录制总容量上限'),
            content:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,
              children:[
                Wrap(spacing:8,children:[for(final n in [1,5,20,50,100])
                  ChoiceChip(label:Text(n.toString()+' GiB'),selected:next==n*1024,onSelected:(_)=>
                    update((){revision++;value=(n*1024).toString();}))]),
                const SizedBox(height:16),
                TextFormField(key:ValueKey(revision),initialValue:value,
                  keyboardType:TextInputType.number,inputFormatters:[
                    FilteringTextInputFormatter.digitsOnly,LengthLimitingTextInputFormatter(7)],
                  decoration:InputDecoration(labelText:'自定义容量',suffixText:'MiB',
                    errorText:valid?null:'请输入 1 到 1048576'),
                  onChanged:(v)=>update(()=>value=v)),
                if(jobs.cleanupAllowed && valid && next<old)
                  const Padding(padding:EdgeInsets.only(top:8),child:Text('降低上限后会自动清理较早完成的录制。')),
              ]),
            actions:[
              TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
              FilledButton(onPressed:valid?()=>Navigator.pop(ctx,next):null,child:const AstraText('保存')),
            ]);
        }));
      if(result!=null && context.mounted) set('maxCacheMB',result);
    }
    final schedule=rules.polling;
    final backoff=rules.enabled('enable_backoff');
    return Align(alignment:Alignment.topCenter,heightFactor:1,child:ConstrainedBox(
      constraints:const BoxConstraints(maxWidth:760),child:SingleChildScrollView(
        padding:const EdgeInsets.only(bottom:32),child:Column(
          mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          section('下次录制生效，现有任务保留原参数'),
          mark('default_quality',_systemLine(tv,'默认录制画质',() async {
            final pick=await _systemChoice(context,tv,'默认录制画质',RecordingPolicy.qualities,
                selected:RecordingPolicy.qualities.indexOf(rules.quality),
                info:'来源没有所选档位时，按画质顺序选择最接近的一档。');
            if(pick!=null) set('default_quality',RecordingPolicy.qualities[pick]);
          },first:true,value:rules.quality)),
          toggle('录制时优先选流，不跟随播放画质','recorder_prefer_best_stream'),
          toggle('同时保存弹幕','recorder_record_danmaku'),
          if(on('recorder_record_danmaku') || target=='recordDanmakuGifts') toggle('弹幕中包含礼物','recordDanmakuGifts'),
          toggle('完成后尝试转封装为 MP4','remuxMP4'),
          options('单个文件上限','clipLimitMB',[0,256,512,1024,2048,4096,8192,16384],' MiB'),
          section('录制文件'),
          if(storage!=null)...[
            mark('recordSavePath',_systemLine(tv,'录制目录',directory,value:storage.folderPath)),
            toggle('使用拼音命名主播文件夹','recorder_folder_naming_strategy'),
            mark('maxCacheMB',_systemLine(tv,'录制总容量上限',budget,value:rules.number('maxCacheMB').toString()+' MiB')),
            mark('enableCacheLimit',_systemLine(tv,'超过上限时自动清理旧录制',retention,toggle:jobs.cleanupAllowed)),
            mark('used',_systemLine(tv,'已发现的录制文件',() async {
              await jobs.refresh();
              if(context.mounted) draw((){});
            },value:jobs.files.length.toString()+' 份 · '+_bytes(jobs.files.fold<int>(0,(n,f)=>n+f.size)))),
            mark('clear',_systemLine(tv,cleaning?'正在核对录制文件…':'清理已完成的录制',() async {
              if(cleaning) return;
              draw(()=>cleaning=true);
              try { await _confirmCleanup(context,jobs); }
              finally { if(context.mounted) draw(()=>cleaning=false); }
            },icon:Icons.delete_outline,value:'仅当前目录，确认后删除')),
          ],
          section('并发与断线'),
          options('最大同时录制任务数','maxTaskCount',[for(int i=1;i<=10;i++) i],' 路'),
          options('网络读写超时','recorder_rw_timeout',[15,30,60],' 秒'),
          options('输入缓冲队列','recorder_thread_queue_size',[512,1024,2048,4096,8192],' 包'),
          options('临时分段时长','segmentTime',[60,120,180,300,600,900,1800,3600],' 秒'),
          Padding(padding:const EdgeInsets.symmetric(horizontal:16,vertical:6),
              child:Text('停止后按顺序合并为一份原片。请预留分段合并时的临时空间。',
                  style:TextStyle(color:tv?_tvSoft:Theme.of(context).colorScheme.onSurfaceVariant))),
          toggle('断线后自动重连','autoReconnect'),
          if(rules.retry || target=='max_retry_count' || target=='retry_delay')...[
            options('最大重试次数','max_retry_count',[for(int i=1;i<=20;i++) i],' 次'),
            options('重试等待时间','retry_delay',[5,10,15,20,30,45,60,90,120],' 秒'),
          ],
          if(s.recordingPermission!=null)
            _systemLine(tv,'录制通知权限',() async {
              final ok=await s.recordingPermission!();
              if(context.mounted) notice(context,ok?'已允许通知':'请在系统中检查通知和录制通道权限');
            },value:'通知栏可停止全部录制'),
          section('开播自动录制'),
          toggle('开启开播检测','enable_polling'),
          if(schedule || target=='live_check_interval')
            options('开播检查间隔','live_check_interval',[10,15,20,30,45,60,90,120,180,240,300],' 秒'),
          if(schedule || rules.retry || target=='max_check_interval' || target=='enable_backoff')...[
            toggle('连续失败后逐步延长等待','enable_backoff'),
            if(backoff || target=='max_check_interval') options('最长等待时间','max_check_interval',[300,600,900,1200,1800,2400,3600],' 秒'),
          ],
          toggle('启动应用时继续等待和中断的任务','auto_start_on_boot'),
          Padding(padding:const EdgeInsets.all(16),child:Text(
            '仅在应用运行期间检查开播。手动暂停的任务不会自行恢复。原片与转封装文件分开保存，移除任务会保留文件。',
            style:TextStyle(color:tv?_tvSoft:Theme.of(context).colorScheme.onSurfaceVariant))),
        ]))));
  });
}

Future<void> _taskOptions(BuildContext context,Services s,Room room) async {
  final t=s.recorder[room.id];
  var quality=t?.quality;
  var chat=t?.recordMessages;
  const values=[null,...RecordingPolicy.qualities];
  const chatOptions=[null,true,false];
  const chatNames=['跟随全局','保存弹幕','不保存弹幕'];
  final tv=s.televisionLayout;
  final apply=await _roomSheet<bool>(context,StatefulBuilder(builder:(ctx,draw)=>
    ColoredBox(color:tv?_tvPanel:Theme.of(ctx).colorScheme.surface,
      child:ListView(padding:const EdgeInsets.all(16),children:[
        Text(room.name+' · 录制参数',maxLines:2,overflow:TextOverflow.ellipsis,
          style:Theme.of(ctx).textTheme.titleMedium?.copyWith(color:tv?_tvInk:null)),
        const SizedBox(height:14),
        _systemLine(tv,'本房间画质',() async {
          final pick=await _systemChoice(ctx,tv,'本房间画质',[for(final q in values) q??'跟随全局']);
          if(ctx.mounted && pick!=null) draw(()=>quality=values[pick]);
        },value:quality??'跟随全局',first:true),
        _systemLine(tv,'本房间弹幕',() async {
          final pick=await _systemChoice(ctx,tv,'本房间弹幕',chatNames);
          if(ctx.mounted && pick!=null) draw(()=>chat=chatOptions[pick]);
        },value:chatNames[chatOptions.indexOf(chat)]),
        const SizedBox(height:16),
        OverflowBar(spacing:8,children:[
          TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('下次录制生效')),
        ]),
      ]))),label:'取消录制设置');
  if(context.mounted && apply==true) {
    s.recorder.customize(room,quality:quality,messages:chat);
  }
}

class _Records extends StatefulWidget {
  const _Records(this.s, this.open, this.goLive);
  final Services s;
  final Future<void> Function(Room) open;
  final VoidCallback goLive;
  @override
  State<_Records> createState() => _RecordsState();
}

class _RecordsState extends State<_Records> {
  Recorder get jobs => widget.s.recorder;
  bool saved = false;
  String filter = '全部';
  @override
  void initState() {
    super.initState();
    jobs.refresh();
  }

  Widget row(Iterable<Widget> items) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final w in items)
          Padding(padding: const EdgeInsets.only(right: 8), child: w),
      ],
    ),
  );
  Widget empty() => Center(
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.folder_special_outlined, size: 42),
          const SizedBox(height: 14),
          Text(
            saved
                ? '暂无已保存文件'
                : filter == '全部'
                ? '暂无录制任务'
                : '没有匹配的任务',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          const Text('从直播间开始录制，任务会出现在这里。'),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: widget.goLive,
            icon: const Icon(Icons.live_tv),
            label: const Text('去看直播'),
          ),
        ],
      ),
    ),
  );
  Future<void> _forgetTask(RecordTask task) async {
    final choice=await _systemChoice(context,widget.s.televisionLayout,'移除这条录制任务？',
        ['取消','移除任务'],info:task.room.name+' · 同时取消排队、重试和开播自动录制。已保存的视频与弹幕将保留。');
    if(!mounted || choice!=1 || !identical(jobs[task.room.id],task)) return;
    if(task.running) { notice(context,'任务已开始录制，请先停止录制'); return; }
    jobs.forget(task);
  }

  Future<void> _failureReason(RecordTask task) async {
    final reason=task.note?.trim();
    final category=switch(task.lastFailure) {
      Problem.transport=>'网络连接中断或超时',Problem.login=>'平台登录状态不可用',
      Problem.throttled=>'平台暂时限制请求频率',Problem.unsupported=>'录制格式暂不支持',
      Problem.malformed=>'来源返回的数据不完整',Problem.decoder=>'媒体处理未完成',
      Problem.offline=>'主播未开播',Problem.cancelled=>'任务取消',
      Problem.unavailable=>'取流或文件保存未完成',null=>null,
    };
    await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
      scrollable:true,title:const Text('录制详情'),
      content:SelectableText([
        task.room.name+' · '+_states[task.phase]!,
        if(reason!=null && reason.isNotEmpty) reason,
        if(category!=null) '上次失败 · '+category,
        if(task.failedAt!=null) task.failedAt!.toLocal().toString().split('.').first,
        if(task.failureDetail!=null && task.failureDetail!=reason) task.failureDetail!,
        if(task.nextCheck!=null) '下次检查 '+task.nextCheck!.toLocal().toString().split('.').first,
        if(task.lastFile!=null) '上次保存 '+task.lastFile!,
      ].join('

')),
      actions:[TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx),child:const Text('关闭'))]));
  }

  Widget task(RecordTask t) {
    final waiting=t.automatic && !t.cancellable;
    final label=t.queued?'取消排队':t.running?'停止录制':t.cancellable?'取消重试':
        waiting?(t.suspended?'继续等待':'立即录制'):t.phase==RecordPhase.failed?'重试':'开始录制';
    final next=t.nextCheck?.toLocal();
    final nextTime=next==null?null:_clockText(next.hour*60+next.minute)+':'+next.second.toString().padLeft(2,'0');
    final status=t.queued?'排队中':t.suspended?'已暂停':t.retries>0 && next!=null?'等待重试':_states[t.phase]!;
    final start = t.started;
    final details = t.running && start != null
        ? _duration(DateTime.now().difference(start)) + ' · ' + _bytes(t.bytes)
        : t.note;
    final picture=t.room.cover;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          ListTile(
            leading: picture == null
                ? const Icon(Icons.live_tv)
                : ClipRRect(
                    borderRadius: BorderRadius.circular(7),
                    child: SizedBox(width:68,height:42,
                      child:_VisibleCover(widget.s.covers,picture,180)),
                  ),
            title: Text(
              t.room.name,
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
            ),
            subtitle: Text(
              t.room.title,
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
            ),
            onTap: () => widget.open(t.room),
            trailing: PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'auto') {
                  jobs.automatic(t.room, !t.automatic);
                }
                if(v=='pause') jobs.stop(t);
                if(v=='record') unawaited(jobs.start(t.room));
                if(v=='settings') unawaited(_taskOptions(context,widget.s,t.room));
                if(v=='reason') unawaited(_failureReason(t));
                if(v=='remove') unawaited(_forgetTask(t));
              },
              itemBuilder: (_) => [
                if(t.note!=null || t.lastFailure!=null || t.phase==RecordPhase.failed)
                  const PopupMenuItem(value:'reason',child:Text('查看完整原因')),
                const PopupMenuItem(value:'settings',child:Text('本房间录制参数')),
                if(waiting && !t.suspended)
                  const PopupMenuItem(value:'pause',child:Text('暂停等待开播')),
                if(waiting && t.suspended)
                  const PopupMenuItem(value:'record',child:Text('立即开始录制')),
                if (!['direct', 'iptv'].contains(t.room.id.source))
                  PopupMenuItem(
                    value: 'auto',
                    child: Text(t.automatic ? '关闭开播自动录制' : '开播自动录制'),
                  ),
                if (!t.running)
                  const PopupMenuItem(
                    value: 'remove',
                    child: Text('移除任务，保留文件'),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [
                    status,
                    if (t.automatic) '自动',
                    if(t.running && t.actualQuality!=null) t.actualQuality!,
                    if(t.retries>0) '重试 '+t.retries.toString(),
                    if(nextTime!=null) nextTime,
                    ?details,
                  ].join('  '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: t.phase == RecordPhase.failed
                        ? Theme.of(context).colorScheme.error
                        : Theme.of(context).colorScheme.primary,
                  ),
                ),
                if(t.lastFailure!=null || t.phase==RecordPhase.failed || t.note!=null && t.retries>0)
                  TextButton.icon(onPressed:()=>_failureReason(t),icon:const Icon(Icons.info_outline),
                      label:const Text('查看原因')),
                const Divider(),
                OverflowBar(
                  alignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TextButton(
                      onPressed: () => setState(() => saved = true),
                      child: const Text('查看文件'),
                    ),
                    FilledButton.tonal(
                      onPressed: t.phase == RecordPhase.stopping
                          ? null
                          : () {
                              if (t.cancellable) {
                                jobs.stop(t);
                              } else if(waiting && t.suspended) {
                                jobs.automatic(t.room,true);
                              } else {
                                jobs.start(t.room);
                              }
                            },
                      child: Text(label),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _fileAction(String command, CapturedFile item) async {
    try {
      if (command == 'play') {
        await widget.open(jobs.archive.open(item));
      }
      if (command == 'convert') {
        final message = await jobs.convert(item);
        if (mounted) notice(context, message ?? '已另存 MP4，原片保留');
      }
      if (command == 'export') {
        final message=await jobs.hold(item,()=>widget.s.exportFile(jobs.archive.open(item).link!));
        if (mounted && message != null) notice(context, message);
      }
      if (command == 'delete') {
        final yes = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('删除这份录制？'),
            content: Text(item.name + ' · ' + item.id),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const AstraText('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const AstraText('删除'),
              ),
            ],
          ),
        );
        if (yes == true) await jobs.remove(item);
      }
    } catch (e) {
      if (mounted)
        notice(context, e is Failure ? e.description : '操作失败，请检查文件或目录权限');
    }
  }

  Widget file(CapturedFile item) {
    final busy = jobs.converting.contains(item.id);
    final ext = item.id.split('.')[1].toUpperCase();
    return Card(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.movie_outlined),
            title: Text(
              item.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              item.created.toLocal().toString().split('.').first +
                  ' · ' +
                  _bytes(item.size),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: PopupMenuButton<String>(
              onSelected: (v) => _fileAction(v, item),
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'export', child: Text('导出原文件')),
                if (!busy && !item.id.endsWith('.mp4'))
                  const PopupMenuItem(value: 'convert', child: Text('另存为 MP4')),
                if (!busy)
                  const PopupMenuItem(value: 'delete', child: Text('删除文件')),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    busy
                        ? '正在转封装'
                        : item.incomplete
                        ? '中断原片 · ' + ext
                        : jobs.needsExport(item)?'原片已保留 · 待转封装':ext,
                  ),
                ),
                FilledButton.tonal(
                  onPressed: () => _fileAction('play', item),
                  child: const AstraText('播放'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream: jobs.changes,
    builder: (ctx, _) {
      final cards = jobs.tasks.toList().reversed.toList();
      final groups = <String, List<RecordTask>>{
        '全部': cards,
        '录制中': cards.where((t) => t.running).toList(),
        '排队中':cards.where((t)=>t.queued).toList(),
        '重试中':cards.where((t)=>!t.running && !t.queued && t.retries>0).toList(),
        for (final p in [
          RecordPhase.waiting,
          RecordPhase.saved,
          RecordPhase.failed,
          RecordPhase.idle,
        ])
          _states[p]!:cards.where((t)=>!t.queued && (t.suspended?p==RecordPhase.idle:
              t.phase==p && (p!=RecordPhase.waiting || t.retries==0))).toList(),
      };
      final list = groups[filter]!;
      final count = saved ? jobs.files.length : list.length;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            row([
              for (final pair in [(false, '任务'), (true, '已保存文件')])
                ChoiceChip(
                  selected: saved == pair.$1,
                  label: Text(pair.$2),
                  onSelected: (_) => setState(() => saved = pair.$1),
                ),
            ]),
            if(jobs.backgroundWarning case final warning?)
              Text(warning,maxLines:2,overflow:TextOverflow.ellipsis,
                style:TextStyle(color:Theme.of(ctx).colorScheme.error)),
            if(jobs.storageWarning case final alert?)
              Text(alert,style:TextStyle(color:Theme.of(ctx).colorScheme.error)),
            if(!saved && !jobs.policy.polling && cards.any((t)=>t.automatic))
              ListTile(leading:const Icon(Icons.notifications_paused_outlined),
                title:const Text('开播检测已暂停'),
                trailing:TextButton(onPressed:() {
                  widget.s.library.setPreference('enable_polling',true);
                  jobs.optionsChanged('enable_polling');
                },child:const Text('开启检测'))),
            if (!saved)
              row([
                for (final e in groups.entries)
                  ChoiceChip(
                    selected: filter == e.key,
                    label: Text(e.key + ' ' + e.value.length.toString()),
                    onSelected: (_) => setState(() => filter = e.key),
                  ),
              ]),
            Expanded(
              child: count == 0
                  ? empty()
                  : LayoutBuilder(
                      builder: (ctx, c) {
                        final columns = (c.maxWidth / 360).floor().clamp(1, 4);
                        return ListView.builder(
                          padding: const EdgeInsets.only(top: 8, bottom: 100),
                          itemCount: (count / columns).ceil(),
                          itemBuilder: (_, i) => Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (
                                int j = i * columns;
                                j < (i + 1) * columns;
                                j++
                              )
                                Expanded(
                                  child: j >= count
                                      ? const SizedBox.shrink()
                                      : saved
                                      ? file(jobs.files[j])
                                      : task(list[j]),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      );
    },
  );
}
