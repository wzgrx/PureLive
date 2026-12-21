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

String _savingLabel(Recorder jobs,RecordTask? task)=>
    task!=null && task.exporting
        ? (jobs.processingTask(task)?'正在转封装':'等待转封装')
        : '正在保存';

String _bytes(int size) => size >= 1073741824
    ? (size / 1073741824).toStringAsFixed(2) + ' GB'
    : (size / 1048576).toStringAsFixed(1) + ' MB';
String _duration(Duration d) => [
  d.inHours,
  d.inMinutes.remainder(60),
  d.inSeconds.remainder(60),
].map((n) => n.toString().padLeft(2, '0')).join(':');

Future<void> _requestRecording(Services services,Room room,WatchSession session) {
  if (!Recorder.matchesPlayerRoom(room,session.room) ||
      services.recorder.activeFor(room)!=null) return Future.value();
  final live=session.info;
  if (live!=null && !Recorder.matchesPlayerRoom(room,live.room)) return Future.value();
  final index=session.selected;
  return services.recorder.start(room,fromPlayer:true,playback:live,
      selected:live==null || index<0 || index>=live.lines.length?null:live.lines[index]);
}

// A writer may have started from a vanity number while the player already
// shows the canonical room. A saved file by itself never owns the button.
RecordTask? _roomTask(Recorder jobs,Room room)=>jobs.activeFor(room)??jobs[room.id];

class _RecordAction extends StatelessWidget {
  const _RecordAction(this.services,this.session,{this.row=false,this.toolbar=false,this.bound,this.current});
  final Room? bound;
  final bool Function()? current;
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
      key:ValueKey((session,room.id,room.streamOccurrence,room.status,
          room.streamOccurrence.isEmpty?room.started:null,room.userId,room.facts?.anchorId)),
      stream: recorder.changes,
      builder: (ctx, _) {
        final t=_roomTask(recorder,room);
        final stamp=t?.controlStamp;
        bool sameTask()=>identical(_roomTask(recorder,room),t);
        bool currentAction()=>sameTask() && t?.controlStamp==stamp;
        final active=t!=null && t.cancellable;
        final saving=t?.phase==RecordPhase.stopping;
        final text=ClientWords.of(ctx,saving?_savingLabel(recorder,t):t?.queued==true?'取消排队':
            active && t.running!=true?'取消重试':active?'停止录制':'开始录制');
        bool matches()=>current?.call()!=false && session.stage!=Stage.closing &&
            Recorder.matchesPlayerRoom(room,session.room);
        bool currentRoom() {
          if (!ctx.mounted || !recorder.owner || ModalRoute.isCurrentOf(ctx)==false) return false;
          if (matches()) return true;
          notice(ctx,ClientWords.of(ctx,'录制房间已变化，请重新选择'));
          return false;
        }
        void run() {
          if (saving || !currentRoom() || !currentAction()) return;
          if (t!=null && active) {
            recorder.stop(t);
          } else {
            unawaited(_requestRecording(services,room,session).catchError((Object _) {
              if (ctx.mounted && ModalRoute.isCurrentOf(ctx)==true && matches()) {
                notice(ctx,ClientWords.of(ctx,'录制操作失败，请检查输出位置'));
              }
            }));
          }
        }

        final recording=t?.phase==RecordPhase.recording;
        final joining=saving && t?.exporting!=true?t?.joinProgress:null;
        final progress=joining!=null && joining.isFinite?joining.clamp(0.0,1.0).toDouble():null;
        final state=t==null?null:saving?_savingLabel(recorder,t):t.queued?'排队中':
            t.reconnecting?'重连中':t.phase==RecordPhase.starting?'正在准备录制':
            t.retries>0 && t.nextCheck!=null?'重试中':
            t.suspended?'已暂停':t.automatic && t.phase==RecordPhase.waiting?'开播自动录制':
            t.phase==RecordPhase.idle || t.phase==RecordPhase.saved?null:_states[t.phase];
        final icon = saving && progress!=null
            ? SizedBox.square(dimension:22,child:CircularProgressIndicator(value:progress,strokeWidth:2,
                semanticsLabel:text))
            : Icon(
          recording?AstraIcons.recActive:saving?Icons.save_outlined:
              t?.queued==true?Icons.schedule:t?.reconnecting==true?Icons.sync:
              t?.phase==RecordPhase.starting?Icons.hourglass_top:
              t?.phase==RecordPhase.failed?Icons.error_outline:
              active?Icons.replay:t?.suspended==true?Icons.pause_circle_outline:
              t?.automatic==true?Icons.notifications_active_outlined:AstraIcons.rec,
          color: recording
              ? const Color(0xffff5656)
              : row || toolbar
              ? null
              : Colors.white,
        );
        if (row)
          return Column(
            children: [
              ListTile(
                key:ValueKey(stamp),
                leading: icon,
                title: Text(text),
                subtitle:t==null?null:Column(crossAxisAlignment:CrossAxisAlignment.start,
                  mainAxisSize:MainAxisSize.min,children:[
                    if (!saving) AstraText(t.note??state??_states[t.phase]!),
                    if (recording && t.started!=null)
                      Text(_duration(DateTime.now().difference(t.started!))+' · '+_bytes(t.bytes)),
                    if(t.recordedTrack case final track?)
                      AstraText('录制音轨 · {track}',args:{'track':track},maxLines:2,overflow:TextOverflow.ellipsis),
                  ]),
                onTap:t?.phase==RecordPhase.stopping?null:run,
              ),
              if (t?.queued==true && recorder.atCapacity)
                ListTile(title:const AstraText('最大同时录制任务数'),
                  trailing:Text(recorder.policy.maximum.toString()),
                  onTap:() {
                    if (currentRoom()) unawaited(_openRecordOptions(ctx,services,target:'maxTaskCount'));
                  }),
              ListTile(title:const AstraText('本房间录制参数'),
                leading:const Icon(AstraIcons.adjust),onTap:() {
                  if (currentRoom() && sameTask()) {
                    unawaited(_taskOptions(ctx,services,t?.room??room,current:()=>matches() && sameTask()));
                  }
                }),
              if (!['direct', 'iptv'].contains(room.id.source))
                SwitchListTile(
                  title: const AstraText('开播自动录制'),
                  value: t?.automatic ?? false,
                  onChanged: (v) {
                    if (currentRoom() && currentAction()) recorder.automatic(t?.room??room,v);
                  },
                ),
            ],
          );
        void show() {
          if(!currentRoom()) return;
          unawaited(showModalBottomSheet<void>(context:ctx,useSafeArea:true,showDragHandle:true,
              isScrollControlled:true,builder:(_)=>SingleChildScrollView(child:Column(
                mainAxisSize:MainAxisSize.min,children:[
                  ListTile(title:Text(room.name,maxLines:1,overflow:TextOverflow.ellipsis),
                    subtitle:Text(room.title,maxLines:1,overflow:TextOverflow.ellipsis)),
                  _RecordAction(services,session,row:true,bound:room,current:current),
                ]))));
        }
        final tooltip=[if (state!=null && !saving) ClientWords.of(ctx,state),text,
            if (toolbar) room.name].join(' · ');
        return GestureDetector(onSecondaryTap:show,child:IconButton(
            key:ValueKey(stamp),tooltip:tooltip,onLongPress:show,
            onPressed:t?.phase==RecordPhase.stopping?null:run,icon:icon));
      },
    );
  }
}

Future<void> _recordSettings(BuildContext context, Services s) async {
  if (s.televisionLayout) {
    await _openRecordOptions(context,s);
    return;
  }
  await showModalBottomSheet<void>(context:context,useSafeArea:true,
    showDragHandle:true,isScrollControlled:true,builder:(_)=>_recordOptions(s));
}

Widget _recordOptionsPage(Services s,{String? target}) => s.televisionLayout
    ? _TvLayout('录制设置',_recordOptions(s,target:target),translate:true)
    : Scaffold(appBar:AppBar(title:const AstraText('录制设置')),body:SafeArea(child:_recordOptions(s,target:target)));

Future<void> _openRecordOptions(BuildContext ctx,Services s,{String? target}) =>
    Navigator.push<void>(ctx,MaterialPageRoute<void>(
      settings:const RouteSettings(name:'/record_settings'),
      builder:(_)=>_recordOptionsPage(s,target:target)));

Future<void> _confirmCleanup(BuildContext context,Recorder jobs) async {
  try {
    final folder=jobs.storage?.folderPath;
    bool current()=>context.mounted && jobs.owner && folder!=null &&
        jobs.storage?.folderPath==folder && ModalRoute.isCurrentOf(context)==true;
    final plan=await jobs.previewCleanup();
    if(!context.mounted || !current()) return;
    if(plan==null) { notice(context,'录制目录正忙，请稍后重试'); return; }
    if(plan.count==0) { notice(context,'当前目录没有可清理的已完成录制'); return; }
    final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      scrollable:true,title:Text('永久删除 '+plan.count.toString()+' 份录制？'),
      content:Text('预计释放 '+_bytes(plan.bytes)+'。将删除当前目录中已完成的原片、转封装文件和对应弹幕，包括最近一场。'
          '正在使用、等待转换和未完成的文件会保留。此操作不可撤销。\n\n'+plan.folder),
      actions:[
        TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx,false),child:const AstraText('取消')),
        FilledButton(style:FilledButton.styleFrom(backgroundColor:Theme.of(ctx).colorScheme.error,
            foregroundColor:Theme.of(ctx).colorScheme.onError),
            onPressed:()=>Navigator.pop(ctx,true),child:const Text('永久删除')),
      ]));
    if(confirmed!=true || !context.mounted || !current()) return;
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
    bool on(String key)=>key=='remuxMP4'?store.remuxOnFinish:
        preferenceRules.containsKey(key)?rules.enabled(key):store.preference(key)==true;
    Widget mark(String key,Widget control) {
      if(key!=target) return control;
      final hint=switch(key) {
        'max_retry_count' || 'retry_delay' when !rules.retry=>'开启「断线后自动重连」后生效。',
        'live_check_interval' when !rules.polling=>'开启「开播检测」后生效。',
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
      String label(int n) {
        if (n==0) return ClientWords.of(context,'不限');
        if (key=='segmentTime' && n%60==0) {
          return ClientWords.of(context,'{minutes} 分钟',args:{'minutes':n~/60});
        }
        if (suffix==' 秒') return ClientWords.of(context,'{seconds} 秒',args:{'seconds':n});
        if (key=='maxTaskCount') return ClientWords.of(context,'{count} 路',args:{'count':n});
        return n.toString()+suffix;
      }
      Future<void> choose(int from) async {
        final pick=await _systemChoice(context,tv,ClientWords.of(context,title),choices.map(label).toList(),
            selected:choices.indexOf(from));
        if(pick==null || !context.mounted || ModalRoute.isCurrentOf(context)!=true) return;
        if (preferenceRules.containsKey(key) && rules.number(key)!=from) {
          notice(context,ClientWords.of(context,'录制状态已变化，请重新确认'));
          draw((){});
          return;
        }
        set(key,choices[pick]);
      }
      Widget line(int n)=>_systemLine(tv,title,()=>choose(n),value:label(n));
      if (key!='maxTaskCount') return mark(key,line(current));
      return mark(key,StreamBuilder<int>(stream:jobs.changes.map((_)=>rules.maximum).distinct(),
          builder:(ctx,_) {
        final n=rules.maximum;
        if (tv) return line(n);
        Widget adjust(int delta) {
          final more=delta>0;
          return IconButton(
            key:ValueKey(more?'record-max-tasks-increase':'record-max-tasks-decrease'),
            tooltip:ClientWords.of(ctx,title)+(more?' +1':' −1'),
            onPressed:!values.contains(n+delta)?null:() {
              final next=rules.maximum+delta;
              if (values.contains(next)) set(key,next);
            },icon:Icon(more?Icons.add:Icons.remove));
        }
        final controls=Row(mainAxisSize:MainAxisSize.min,children:[
          adjust(-1),Text(n.toString()),adjust(1),
        ]);
        return LayoutBuilder(builder:(layout,box) {
          if (box.maxWidth<300+MediaQuery.textScalerOf(layout).scale(48)) {
            return Column(children:[line(n),controls]);
          }
          return Row(children:[Expanded(child:line(n)),controls]);
        });
      }));
    }
    Widget section(String label)=>Padding(padding:const EdgeInsets.fromLTRB(16,18,16,6),
        child:Text(label,style:Theme.of(context).textTheme.titleSmall?.copyWith(
          color:tv?_tvSoft:Theme.of(context).colorScheme.primary)));
    final storage=jobs.storage;
    final usage=jobs.folderUsage;
    Future<void> directory() async {
      if(storage==null) return;
      String label(String key)=>ClientWords.of(context,key);
      if(jobs.importing) {notice(context,label('正在导入录制，请完成后再切换目录'));return;}
      final picked=await _systemChoice(context,tv,label('录制目录'),[
        if(storage.canChooseFolder) label(tv || s.operatingSystem=='android'?'选择存储卷或上级文件夹':'选择上级文件夹'),
        if(storage.canChooseFolder) label('恢复应用默认目录'),
        label('复制当前路径'),
      ],info:[
        storage.folderPath,label('原有录制留在原处。'),
        label(s.operatingSystem=='android'?'应用专属目录会随卸载删除，请提前导出。共享目录只使用所选位置下的录制库。':'可从已保存文件中导出。'),
      ].join('\n'));
      if(picked==null || !context.mounted) return;
      if(!storage.canChooseFolder || picked==2) {
        await Clipboard.setData(ClipboardData(text:storage.folderPath));
        if(context.mounted) notice(context,label('已复制录制目录'));
        return;
      }
      try {
        if(!await storage.changeFolder(reset:picked==1)) return;
        jobs.optionsChanged('recordSavePath');
        await jobs.refresh();
        if(context.mounted) {
          draw((){});
          notice(context,label('新录制将保存在所选目录。原文件保留，自动清理已关闭。'));
        }
      } catch (e) {
        if(context.mounted) notice(context,label(e is Failure?e.description:'目录不可用，请检查写入权限'));
      }
    }
    // Consent covers the folder and limit shown in this dialog. A different
    // window can change either of them while the confirmation is open.
    Json cleanupSettings()=>{for(final key in const [
      'recordSavePath','recordCleanupConsent','enableCacheLimit','maxCacheMB',
    ]) key:store.preference(key)};
    void applyCleanup(String root,Json before,Json updates,String key) {
      if (!context.mounted || ModalRoute.isCurrentOf(context)!=true) return;
      try {
        if (!jobs.owner || root!=jobs.storage?.folderPath ||
            !replacePreferenceGroup(store,before,updates)) {
          notice(context,ClientWords.of(context,'录制状态已变化，请重新确认'));
        } else {
          jobs.optionsChanged(key);
        }
        draw((){});
      } catch (_) {
        notice(context,'设置保存失败，请检查磁盘空间');
      }
    }
    Future<void> retention() async {
      if(storage==null) return;
      final root=storage.folderPath;
      final before=cleanupSettings();
      if(jobs.cleanupAllowed) {
        applyCleanup(root,before,{'enableCacheLimit':false,'recordCleanupConsent':null},'enableCacheLimit');
        return;
      }
      final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
        scrollable:true,title:const Text('开启自动清理旧录制？'),
        content:Text('录制超过 '+rules.number('maxCacheMB').toString()+' MiB 后，将从最早完成的录制开始永久删除，'
          '包括原片、转封装文件和对应弹幕。最新一场、中断文件和正在使用的录制会保留。\n\n仅限此目录\n'+root),
        actions:[
          TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx,false),child:const AstraText('取消')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('开启自动清理')),
        ]));
      if(yes==true) {
        applyCleanup(root,before,{'recordCleanupConsent':root,'enableCacheLimit':true},'enableCacheLimit');
      }
    }
    Future<void> budget() async {
      if (storage==null) return;
      final root=storage.folderPath;
      final before=cleanupSettings();
      final cleanup=jobs.cleanupAllowed;
      final old=rules.number('maxCacheMB');
      var value=old.toString();
      int revision=0;
      final result=await showDialog<int>(context:context,builder:(ctx)=>StatefulBuilder(
        builder:(ctx,update) {
          final next=int.tryParse(value.trim());
          final valid=next!=null && next>0 && next<=1048576;
          return AlertDialog(scrollable:true,title:const AstraText('录制总容量上限'),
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
                if(cleanup && valid && next<old)
                  Padding(padding:const EdgeInsets.only(top:8),child:Text('降低上限后会自动清理较早完成的录制。\n'+root)),
              ]),
            actions:[
              TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
              FilledButton(onPressed:valid?()=>Navigator.pop(ctx,next):null,child:const AstraText('保存')),
            ]);
        }));
      if(result!=null && result!=old) applyCleanup(root,before,{'maxCacheMB':result},'maxCacheMB');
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
          // A room can opt in to XML independently of the global chat default.
          toggle('录制弹幕时包含礼物','recordDanmakuGifts'),
          if (on('recorder_record_danmaku') || on('recordDanmakuGifts'))
            Padding(padding:const EdgeInsets.fromLTRB(16,0,16,12),child:Text(
              '弹幕单独保存在同名 XML 文件中，可在录制中心导出。文件包含昵称和消息内容。',
              style:Theme.of(context).textTheme.bodyMedium)),
          toggle('完成后尝试转封装为 MP4','remuxMP4'),
          options('单个文件上限','clipLimitMB',[0,256,512,1024,2048,4096,8192,16384],' MiB'),
          section('录制文件'),
          if(storage!=null)...[
            mark('recordSavePath',_systemLine(tv,ClientWords.of(context,'录制目录'),directory,value:storage.folderPath)),
            if (jobs.older!=null)
              _systemLine(tv,'导入旧版录制',() async {
                await _olderRecordings(context,s);
                if (context.mounted) draw((){});
              },icon:Icons.drive_file_move_outlined,value:'复制到当前录制库'),
            toggle('使用拼音命名主播文件夹','recorder_folder_naming_strategy'),
            mark('maxCacheMB',_systemLine(tv,'录制总容量上限',budget,value:rules.number('maxCacheMB').toString()+' MiB')),
            mark('enableCacheLimit',_systemLine(tv,'超过上限时自动清理旧录制',retention,toggle:jobs.cleanupAllowed)),
            mark('used',_systemLine(tv,ClientWords.of(context,'当前目录占用'),() async {
              await jobs.refresh();
              if(context.mounted) draw((){});
            },value:usage.count.toString()+' · '+_bytes(usage.bytes))),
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
              child:AstraText('到达分段时长后继续录制，停止时合并。请预留合并空间。单个文件达到容量上限时会停止。',
                  style:TextStyle(color:tv?_tvSoft:Theme.of(context).colorScheme.onSurfaceVariant))),
          toggle('断线后自动重连','autoReconnect'),
          if(rules.retry || target=='max_retry_count' || target=='retry_delay')...[
            options('最大重试次数','max_retry_count',[for(int i=1;i<=20;i++) i],' 次'),
            options('重试等待时间','retry_delay',[5,10,15,20,30,45,60,90,120],' 秒'),
          ],
          if(s.recordingPermission!=null)
            _systemLine(tv,'录制通知权限',()=>_recordNotifications(context,s),
                value:'通知栏可停止全部录制'),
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

Future<void> _taskOptions(BuildContext context,Services s,Room room,{bool Function()? current}) async {
  final t=s.recorder[room.id];
  final previousQuality=t?.quality,previousMessages=t?.recordMessages;
  var quality=previousQuality;
  var chat=previousMessages;
  const values=[null,...RecordingPolicy.qualities];
  const chatOptions=[null,true,false];
  const chatNames=['跟随全局','保存弹幕','不保存弹幕'];
  final tv=s.televisionLayout;
  String label(BuildContext c,String key)=>ClientWords.of(c,key,role:'recorder');
  final apply=await _roomSheet<bool>(context,StatefulBuilder(builder:(ctx,draw)=>
    ColoredBox(color:tv?_tvPanel:Theme.of(ctx).colorScheme.surface,
      child:ListView(padding:const EdgeInsets.all(16),children:[
        Text(room.name+' · '+label(ctx,'本房间录制参数'),maxLines:2,overflow:TextOverflow.ellipsis,
          style:Theme.of(ctx).textTheme.titleMedium?.copyWith(color:tv?_tvInk:null)),
        const SizedBox(height:14),
        _systemLine(tv,label(ctx,'本房间画质'),() async {
          final pick=await _systemChoice(ctx,tv,label(ctx,'本房间画质'),[for(final q in values) label(ctx,q??'跟随全局')],selected:values.indexOf(quality));
          if(ctx.mounted && pick!=null) draw(()=>quality=values[pick]);
        },value:label(ctx,quality??'跟随全局'),first:true),
        _systemLine(tv,label(ctx,'本房间弹幕'),() async {
          final pick=await _systemChoice(ctx,tv,label(ctx,'本房间弹幕'),[for(final key in chatNames) label(ctx,key)],selected:chatOptions.indexOf(chat));
          if(ctx.mounted && pick!=null) draw(()=>chat=chatOptions[pick]);
        },value:label(ctx,chatNames[chatOptions.indexOf(chat)])),
        const SizedBox(height:16),
        OverflowBar(spacing:8,children:[
          TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const AstraText('下次录制生效')),
        ]),
      ]))),label:label(context,'取消'));
  if(context.mounted && apply==true && ModalRoute.isCurrentOf(context)==true) {
    if (current?.call()==false) {
      notice(context,ClientWords.of(context,'录制房间已变化，请重新选择'));
      return;
    }
    // A removed task must not be recreated by a late sheet result. A phase
    // change alone is fine because these options affect only the next run.
    final latest=s.recorder[room.id];
    if (!s.recorder.owner || !identical(t,latest) ||
        latest?.quality!=previousQuality || latest?.recordMessages!=previousMessages) {
      notice(context,ClientWords.of(context,'录制状态已变化，请重新确认'));
      return;
    }
    s.recorder.customize(room,quality:quality,messages:chat);
  }
}

Future<Room?> _browseRecordings(NavigatorState nav,Services s)=>
    nav.push<Room>(MaterialPageRoute<Room>(builder:(ctx)=>Scaffold(
          appBar:AppBar(title:const AstraText('录制中心'),actions:[
            IconButton(tooltip:ClientWords.of(ctx,'录制设置'),onPressed:()=>_recordSettings(ctx,s),icon:const Icon(AstraIcons.prefs)),
          ]),body:SafeArea(child:_Records(s,(room) async {
            if(ctx.mounted && ModalRoute.isCurrentOf(ctx)==true) Navigator.pop(ctx,room);
          },(){
            if(ctx.mounted && ModalRoute.isCurrentOf(ctx)==true) Navigator.pop(ctx);
          })))));

// All ways of invoking a card's menu go through the same anchored button.
// The parent keys this header by the exact task attempt or file snapshot.
class _RecordingHeader extends StatefulWidget {
  const _RecordingHeader({super.key,required this.title,required this.subtitle,
    required this.leading,required this.tv,required this.open,required this.onSelected,
    required this.items});
  final String title,subtitle;
  final Widget leading;
  final bool tv;
  final VoidCallback open;
  final ValueChanged<String> onSelected;
  final List<PopupMenuEntry<String>> items;
  @override State<_RecordingHeader> createState()=>_RecordingHeaderState();
}

class _RecordingHeaderState extends State<_RecordingHeader> {
  final _button=GlobalKey<PopupMenuButtonState<String>>();
  void _show() {
    if (mounted && ModalRoute.isCurrentOf(context)==true) _button.currentState?.showButtonMenu();
  }
  @override Widget build(BuildContext context) {
    final menu=PopupMenuButton<String>(key:_button,position:PopupMenuPosition.under,
        onSelected:widget.onSelected,itemBuilder:(_)=>widget.items);
    return Focus(canRequestFocus:false,skipTraversal:true,onKeyEvent:(_,event) {
      final key=event.logicalKey;
      if (key!=LogicalKeyboardKey.contextMenu &&
          !(key==LogicalKeyboardKey.f10 && HardwareKeyboard.instance.isShiftPressed)) {
        return KeyEventResult.ignored;
      }
      if (event is KeyDownEvent && !event.synthesized) _show();
      return KeyEventResult.handled;
    },child:GestureDetector(onSecondaryTap:_show,child:LayoutBuilder(builder:(ctx,box) {
      final leading=box.maxWidth>=300?widget.leading:null;
      if (widget.tv) {
        return Row(children:[
          Expanded(child:_TvRow(widget.title,widget.open,held:_show,value:widget.subtitle,leading:leading)),
          menu,
        ]);
      }
      return ListTile(leading:leading,
        title:Text(widget.title,maxLines:1,overflow:TextOverflow.ellipsis),
        subtitle:Text(widget.subtitle,maxLines:2,overflow:TextOverflow.ellipsis),
        onTap:widget.open,onLongPress:_show,trailing:menu);
    })));
  }
}

// Final writes and MP4 packaging share a filter. Only the writer uses
// a capture slot. A retained original with a failed export needs a retry.
String _recordGroup(RecordTask t) {
  if (t.phase==RecordPhase.stopping) return '正在保存';
  if (t.running) return '录制中';
  if (t.queued) return '排队中';
  if (t.exportFailed && !t.cancellable) return '异常';
  if (t.suspended) return '已暂停';
  if (t.retries>0 && t.nextCheck!=null) return '重试中';
  return _states[t.phase]!;
}

String _recordStatus(Recorder jobs,RecordTask task) {
  final group=_recordGroup(task);
  return switch(group) {
    '正在保存'=>_savingLabel(jobs,task),
    '录制中'=>_states[task.phase]!,
    '重试中'=>'等待重试',
    _=>group,
  };
}

int _recordRank(RecordTask task)=>switch (_recordGroup(task)) {
  '录制中'=>task.phase==RecordPhase.recording?0:task.reconnecting?1:3,
  '重试中'=>1,'正在保存'=>2,'排队中'=>4,'待开播'=>5,'异常'=>6,'已保存'=>7,_=>8,
};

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
  bool _initialFilter=true,_waitingDefault=false;
  bool _reading=false,_scanFailed=false;
  final _acting=<String>{};
  List<CapturedFile>? _indexed;
  final _byId=<String,CapturedFile>{};
  int _usedBytes=0;
  String? _indexedFolder;
  @override
  void initState() {
    super.initState();
    unawaited(_refreshFiles());
  }

  Future<void> _refreshFiles() async {
    if (_reading || !jobs.owner || !mounted) return;
    final before=jobs.files;
    setState(() { _reading=true;_scanFailed=false; });
    final success=await jobs.refreshFiles();
    if (!mounted) return;
    setState(() {
      _reading=false;
      _scanFailed=!success && identical(before,jobs.files);
    });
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
    child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.folder_special_outlined, size: 42),
          const SizedBox(height: 14),
          Text(saved?ClientWords.of(context,'暂无已保存文件'):filter=='全部'?
                ClientWords.of(context,'暂无录制任务'):ClientWords.of(context,'没有“{filter}”任务',
                  args:{'filter':ClientWords.of(context,filter)}),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (!saved && filter!='全部')
            TextButton(onPressed:()=>setState(() {filter='全部';_waitingDefault=false;}),child:const AstraText('查看全部任务'))
          else const Text('从直播间开始录制，任务会出现在这里。'),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: widget.goLive,
            icon: const Icon(Icons.live_tv),
            label: const Text('去看直播'),
          ),
        ],
    ),
  );
  void _selectFiles(bool show) {
    if (saved==show) return;
    setState(()=>saved=show);
    if (show) unawaited(_refreshFiles());
  }
  Future<void> _forgetTask(RecordTask task) async {
    final stamp=task.controlStamp;
    final choice=await _systemChoice(context,widget.s.televisionLayout,'移除这条录制任务？',
        ['取消','移除任务'],selected:0,danger:1,
        info:task.room.name+' · 同时取消排队、重试和开播自动录制。已保存的视频与弹幕将保留。');
    if(!mounted || choice!=1 || !jobs.owner || saved || ModalRoute.isCurrentOf(context)!=true) return;
    if(!identical(jobs[task.room.id],task) || task.controlStamp!=stamp) {
      notice(context,ClientWords.of(context,'录制状态已变化，请重新确认'));
      return;
    }
    if(task.running) { notice(context,'任务已开始录制，请先停止录制'); return; }
    jobs.forget(task);
  }

  CapturedFile? _taskFile(RecordTask task) {
    final file=_byId[task.lastFile];
    return file!=null && file.roomKey==task.recordingRoomKey?file:null;
  }

  Future<void> _failureReason(RecordTask task) async {
    // Capture one attempt. A retry or export may finish while the dialog is open.
    final file=_taskFile(task);
    final reason=task.note?.trim()??'';
    final detail=task.failureDetail?.trim()??'';
    final category=switch(task.lastFailure) {
      Problem.transport=>'网络连接中断或超时',Problem.login=>'平台登录状态不可用',
      Problem.throttled=>'平台暂时限制请求频率',Problem.unsupported=>'录制格式暂不支持',
      Problem.malformed=>'来源返回的数据不完整',Problem.decoder=>'媒体处理未完成',
      Problem.offline=>reason.isEmpty && detail.isEmpty?'主播未开播':null,Problem.cancelled=>'任务取消',
      Problem.unavailable=>'取流或文件保存未完成',null=>null,
    };
    const recoveryNote='来自中断录制，尾部可能不完整';
    final recovered=file?.recovered==true;
    final status=_recordStatus(jobs,task);
    final room=task.room.name;
    final failedAt=task.failedAt;
    final next=task.nextCheck;
    final filename=task.lastFile;
    final fileLabel=file?.incomplete==true?'中断原片':file==null?'文件':'上次保存';
    String timestamp(DateTime time)=>time.toLocal().toString().split('.').first;
    await showDialog<void>(context:context,builder:(ctx) {
      String word(String key)=>ClientWords.of(ctx,key);
      final theme=Theme.of(ctx);
      final heading=theme.textTheme.labelLarge?.copyWith(color:theme.colorScheme.primary);
      final notes=<String>{
        if (reason.isNotEmpty) reason,
        if (category!=null) category,
        if (detail.isNotEmpty) detail,
      };
      if (recovered) notes.remove(recoveryNote);
      return AlertDialog(
        scrollable:true,insetPadding:const EdgeInsets.symmetric(horizontal:20,vertical:24),
        title:const AstraText('录制详情'),
        content:SelectableText.rich(TextSpan(children:[
          TextSpan(text:room+' · '+word(status),style:theme.textTheme.titleSmall),
          for (final note in notes) TextSpan(text:'\n'+word(note)),
          if (failedAt!=null) ...[
            TextSpan(text:'\n\n'+word('上次失败'),style:heading),
            TextSpan(text:'\n'+timestamp(failedAt)),
          ],
          if (next!=null) ...[
            TextSpan(text:'\n\n'+word('下次检查'),style:heading),
            TextSpan(text:'\n'+timestamp(next)),
          ],
          if (filename!=null) ...[
            TextSpan(text:'\n\n'+word(fileLabel),style:heading),
            TextSpan(text:'\n'+filename),
            if (recovered) TextSpan(text:'\n'+word(recoveryNote),style:theme.textTheme.bodySmall),
          ],
        ])),
        actions:[TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx),child:const AstraText('关闭'))]);
    });
  }

  Future<void> _retryExport(RecordTask task) async {
    final take=task.lastFile?.split('.').first;
    if (take==null || !jobs.owner || ModalRoute.isCurrentOf(context)==false ||
        _savingText.contains(take) || !_acting.add(take)) return;
    setState(() {});
    try {
      final message=await jobs.retryExport(task);
      if (mounted) notice(context,ClientWords.of(context,message??'已另存 MP4，原片保留'));
    } catch (e) {
      if (mounted) notice(context,ClientWords.of(context,
          e is Failure?e.description:'MP4 转封装未完成，已保留原片'));
    } finally {
      _acting.remove(take);
      if (mounted) setState(() {});
    }
  }

  Widget task(RecordTask t) {
    final stamp=t.controlStamp;
    bool current()=>mounted && jobs.owner && !saved && identical(jobs[t.room.id],t) &&
        t.controlStamp==stamp && ModalRoute.isCurrentOf(context)==true;
    final waiting=t.automatic && !t.cancellable;
    final monitor=waiting && !t.suspended && t.phase==RecordPhase.waiting;
    final finishing=t.phase==RecordPhase.stopping;
    final retryExport=t.exportFailed && !t.cancellable;
    final exporting=t.exporting;
    final savingLabel=_savingLabel(jobs,t);
    final progress=exporting?null:t.joinProgress;
    final join=progress!=null && progress.isFinite?progress.clamp(0.0,1.0).toDouble():null;
    final source=_taskFile(t);
    final last=!t.running && source!=null && !source.incomplete?source:null;
    final label=finishing?savingLabel:retryExport?'重试转封装':t.queued?'取消排队':t.running?'停止录制':t.cancellable?'取消重试':
        waiting?(t.suspended?'继续等待':'立即录制'):t.phase==RecordPhase.failed?'重试':'开始录制';
    final next=t.nextCheck?.toLocal();
    final nextTime=next==null?null:_clockText(next.hour*60+next.minute)+':'+next.second.toString().padLeft(2,'0');
    final status=_recordStatus(jobs,t);
    final start = t.started;
    final details = exporting
        ? (source==null?null:_bytes(source.size))
        : t.running && start != null
        ? _duration(DateTime.now().difference(start)) + ' · ' + _bytes(t.bytes)
        : t.note==null?null:ClientWords.of(context,t.note!);
    final picture=t.room.cover;
    final showFailure=t.lastFailure!=null || t.phase==RecordPhase.failed || t.note!=null && t.retries>0;
    final fileIssue=retryExport || t.lastFailure==Problem.unavailable || t.lastFailure==null && t.phase==RecordPhase.failed;
    void openRoom() { if(current()) unawaited(widget.open(t.room)); }
    return Card(
      key:ValueKey('recorder-card-'+t.room.id.key),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _RecordingHeader(
            key:ValueKey(stamp),tv:widget.s.televisionLayout,
            leading: picture == null
                ? const Icon(Icons.live_tv)
                : ClipRRect(
                    borderRadius: BorderRadius.circular(7),
                    child: SizedBox(width:68,height:42,
                      child:_VisibleCover(widget.s.covers,picture,180)),
                  ),
            title:t.room.name,subtitle:t.room.title,
            open:openRoom,
            onSelected: (v) {
                if (!current()) return;
                if(v=='open') openRoom();
                if (v == 'auto') {
                  jobs.automatic(t.room, !t.automatic);
                }
                if(v=='pause') jobs.stop(t);
                if(v=='record') unawaited(jobs.start(t.room));
                if(v=='settings') unawaited(_taskOptions(context,widget.s,t.room));
                if(v=='reason') unawaited(_failureReason(t));
                if(v=='remove') unawaited(_forgetTask(t));
              },
            items:[
                const PopupMenuItem(value:'open',key:ValueKey('recorder-menu-open'),child:AstraText('进入直播间')),
                if(t.note!=null || showFailure || source?.recovered==true)
                  const PopupMenuItem(value:'reason',child:AstraText('录制详情')),
                const PopupMenuItem(value:'settings',child:AstraText('本房间录制参数')),
                if(waiting && !t.suspended)
                  const PopupMenuItem(value:'pause',child:AstraText('暂停等待开播')),
                if(retryExport || waiting && t.suspended)
                  const PopupMenuItem(value:'record',child:AstraText('开始录制')),
                if (!['direct', 'iptv'].contains(t.room.id.source))
                  PopupMenuItem(
                    value:'auto',key:const ValueKey('recorder-menu-auto'),
                    child:Semantics(toggled:t.automatic,
                      child:AstraText(t.automatic?'关闭开播自动录制':'开播自动录制')),
                  ),
                if (!t.running)
                  const PopupMenuItem(
                    value: 'remove',key:ValueKey('recorder-menu-delete'),
                    child: AstraText('移除任务，保留文件'),
                  ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [
                    ClientWords.of(context,status),
                    if (t.automatic) ClientWords.of(context,'自动'),
                    if(t.running && t.actualQuality!=null) t.actualQuality!,
                    if(t.retries>0) ClientWords.of(context,'重试')+' '+t.retries.toString(),
                    if(nextTime!=null) nextTime,
                    ?details,
                  ].join('  '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: retryExport || t.phase == RecordPhase.failed
                        ? Theme.of(context).colorScheme.error
                        : Theme.of(context).colorScheme.primary,
                  ),
                ),
                if (t.recordedTrack case final track?)
                  Padding(padding:const EdgeInsets.only(top:4),child:AstraText('录制音轨 · {track}',
                      args:{'track':track},maxLines:2,overflow:TextOverflow.ellipsis,
                      style:Theme.of(context).textTheme.bodySmall)),
                if (t.writtenChat case final total?)
                  Padding(padding:const EdgeInsets.only(top:4),
                    child:AstraText('已保存弹幕及互动 {count} 条',args:{'count':total},
                      style:Theme.of(context).textTheme.bodySmall)),
                if (t.chatIssue case final issue?)
                  Semantics(liveRegion:true,child:Padding(padding:const EdgeInsets.only(top:4),
                    child:Text(issue,style:TextStyle(color:Theme.of(context).colorScheme.error)))),
                if(finishing) ...[
                  const SizedBox(height:8),
                  LinearProgressIndicator(key:ValueKey('recorder-finalization-'+t.room.id.key),value:join,
                    semanticsLabel:ClientWords.of(context,exporting?savingLabel:'正在写入最后一段录像，完成后即可播放。')),
                  if(exporting) const AstraText('原片已保留')
                  else if(join!=null) AstraText('正在合并分段 {percent}%',args:{'percent':(join*100).floor()})
                  else const AstraText('正在写入最后一段录像，完成后即可播放。'),
                ] else if (retryExport && t.note==null)
                  const AstraText('转封装失败，原片已保留，可稍后重试')
                else if (monitor)
                  AstraText(jobs.policy.polling?'检测到开播后将自动录制，可随时取消等待。':'开播检测已暂停，恢复检测后将继续等待。'),
                if(showFailure)
                  Wrap(crossAxisAlignment:WrapCrossAlignment.center,spacing:6,children:[
                    TextButton.icon(onPressed:()=>_failureReason(t),icon:const Icon(Icons.info_outline),
                        label:const AstraText('查看原因')),
                    if (t.lastFailure==Problem.offline && !t.running)
                      TextButton.icon(onPressed:openRoom,icon:const Icon(Icons.live_tv),
                        label:const AstraText('进入直播间')),
                    if (fileIssue && jobs.storage!=null && !t.running)
                      TextButton.icon(onPressed:()=>_openRecordOptions(context,widget.s,target:'recordSavePath'),
                        icon:const Icon(Icons.folder_outlined),label:const AstraText('检查录制目录')),
                  ]),
                const Divider(),
                OverflowBar(
                  alignment: MainAxisAlignment.spaceBetween,
                  children: [
                    if(monitor)
                      TextButton(onPressed:(){
                        if(current() && t.phase==RecordPhase.waiting && !t.running && !t.queued) jobs.automatic(t.room,false);
                      },child:const AstraText('取消等待')),
                    if (t.queued && jobs.atCapacity)
                      TextButton(onPressed:()=>_openRecordOptions(context,widget.s,target:'maxTaskCount'),
                        child:const AstraText('最大同时录制任务数')),
                    if(last!=null)
                      TextButton.icon(onPressed:()=>_fileAction('play',last,current:current),icon:const Icon(AstraIcons.play),
                        label:const AstraText('播放录像'))
                    else if(!finishing && !monitor)
                      TextButton(onPressed:()=>_selectFiles(true),child:const AstraText('查看文件')),
                    FilledButton.tonal(
                      key:ValueKey(stamp),
                      onPressed: finishing || retryExport && _acting.contains(t.lastFile?.split('.').first)
                          ? null
                          : () {
                              if (!current()) return;
                              if (retryExport) {
                                unawaited(_retryExport(t));
                              } else if (t.cancellable) {
                                jobs.stop(t);
                              } else if(waiting && t.suspended) {
                                jobs.automatic(t.room,true);
                              } else {
                                jobs.start(t.room);
                              }
                            },
                      child: AstraText(label),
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

  Future<CapturedFile> _checkedRecording(CapturedFile item,String? folder,
      {bool includeChat=false,bool? pending}) async {
    final recorder=jobs;
    if (!await recorder.refreshFiles()) {
      throw const Failure(Problem.unavailable,'录制文件列表读取失败，请重试');
    }
    final latest=recorder.files.where((file)=>_sameRecording(file,item)).firstOrNull;
    if (latest==null || recorder.storage?.folderPath!=folder ||
        includeChat && latest.transcript!=item.transcript ||
        pending!=null && recorder.needsExport(latest)!=pending) {
      throw const Failure(Problem.unavailable,'录制文件已变化，请刷新后再试');
    }
    return latest;
  }

  Future<void> _fileAction(String command,CapturedFile item,{bool Function()? current}) async {
    final take=item.id.split('.').first;
    if (!mounted || !jobs.owner || ModalRoute.of(context)?.isCurrent!=true || current?.call()==false ||
        _savingText.contains(take) || !_acting.add(take)) return;
    final fromFiles=saved,fromFilter=filter;
    final folder=jobs.storage?.folderPath;
    final pending=jobs.needsExport(item);
    setState((){});
    try {
      // Hold the source through confirmation and verification. Release the
      // temporary hold before remove performs its own playback/encoder checks.
      final checked=await jobs.hold<CapturedFile?>(item,() async {
        if (command=='delete') {
          String text(String label)=>ClientWords.of(context,label);
          final answer=await _systemChoice(context,widget.s.televisionLayout,
              text('删除这份录制？'),[text('取消'),text('删除')],selected:0,danger:1,
              info:[
                item.name+' · '+item.id+' · '+_bytes(item.size),
                if (pending) text('这份录制尚未完成转封装，删除后将失去原片。'),
                if (item.incomplete) text('中断原片可能仍可恢复，删除后无法找回。'),
                if (item.transcript!=null) text('同场最后一份录制删除后，配套弹幕也会删除。'),
              ].join('\n'));
          if (answer!=1 || !mounted) return null;
        }
        return _checkedRecording(item,folder,includeChat:command=='delete',
            pending:command=='delete'?pending:null);
      });
      if (!mounted || checked==null || !jobs.owner || saved!=fromFiles || current?.call()==false ||
          !fromFiles && filter!=fromFilter || ModalRoute.of(context)?.isCurrent!=true) return;
      if (command=='play') {
        await jobs.hold(checked,()=>widget.open(jobs.archive.open(checked)));
      } else if (command=='convert') {
        final message=await jobs.convert(checked);
        if (mounted) notice(context,ClientWords.of(context,message??'已另存 MP4，原片保留'));
      } else if (command=='subtitles') {
        await _openRecordingSubtitleConfig(context, widget.s, item);
      } else if (command=='export') {
        final message=await jobs.hold(checked,()=>widget.s.exportFile(jobs.archive.open(checked).link!));
        if (mounted && message!=null) notice(context,ClientWords.of(context,message));
      } else if (command=='delete') {
        await jobs.remove(checked);
      }
    } catch (e) {
      if (mounted)
        notice(context,ClientWords.of(context,e is Failure ? e.description : '操作失败，请检查文件或目录权限'));
    } finally {
      _acting.remove(take);
      if (mounted) setState((){});
    }
  }

  String _transcriptTitle(TranscriptInfo log) {
    if (log.format==TranscriptFormat.jsonLines) return '旧版弹幕 · JSONL';
    if (log.messages==null) return '录制弹幕 · XML';
    return [
      '弹幕 '+log.messages.toString(),
      if ((log.gifts??0)>0) '礼物 '+log.gifts.toString()+' 组',
      if ((log.highlights??0)>0) '醒目留言 '+log.highlights.toString(),
    ].join(' · ');
  }

  final _savingText=<String>{};
  Future<void> _exportTranscript(CapturedFile item) async {
    final take=item.id.split('.').first;
    if (!mounted || !jobs.owner || !saved || ModalRoute.isCurrentOf(context)!=true ||
        _acting.contains(take) || !_savingText.add(take)) return;
    final folder=jobs.storage?.folderPath;
    setState((){});
    try {
      final message=await jobs.hold<String?>(item,() async {
        final checked=await _checkedRecording(item,folder,includeChat:true);
        if (!mounted || !saved || ModalRoute.isCurrentOf(context)!=true) return null;
        return jobs.exportTranscript(checked,widget.s.exportFile);
      });
      if (mounted && message!=null) notice(context,ClientWords.of(context,message));
    } on Failure catch (e) {
      if (mounted) notice(context,ClientWords.of(context,e.description));
    } catch (_) {
      if (mounted) notice(context,ClientWords.of(context,'弹幕导出失败，请检查录制目录和保存位置'));
    } finally {
      _savingText.remove(take);
      if (mounted) setState((){});
    }
  }

  Widget _transcriptRow(CapturedFile item,TranscriptInfo log) {
    final theme=Theme.of(context);
    final take=item.id.split('.').first;
    final locked=_savingText.contains(take);
    final type=log.format==TranscriptFormat.xml?'XML':'JSONL';
    final summary=_transcriptTitle(log);
    final action=locked?'正在导出弹幕':'导出弹幕 '+type;
    return Padding(padding:const EdgeInsets.only(bottom:4),child:Row(children:[
      Icon(AstraIcons.dan,size:19,color:theme.colorScheme.primary),
      const SizedBox(width:9),
      Expanded(child:Text(summary+(log.partial?' · 可能不完整':''),maxLines:3,
        overflow:TextOverflow.ellipsis,style:theme.textTheme.bodyMedium?.copyWith(
            color:log.partial?theme.colorScheme.error:theme.colorScheme.onSurfaceVariant))),
      IconButton(tooltip:action,onPressed:locked || _acting.contains(take)?null:()=>_exportTranscript(item),
        icon:locked?const SizedBox.square(dimension:18,child:CircularProgressIndicator(strokeWidth:2)):
            const Icon(Icons.download_outlined)),
    ]));
  }

  Widget file(CapturedFile item) {
    final busy = jobs.converting.contains(item.id);
    final take=item.id.split('.').first;
    final locked=_acting.contains(take) || _savingText.contains(take);
    final changing = jobs.changingTake(item.id) || locked;
    final error=jobs.exportError(item);
    final format=item.id.split('.')[1].toLowerCase();
    final video=!const {'m4a','mp3','aac'}.contains(format);
    final convertible=(video || format=='aac') && !changing && !item.id.endsWith('.mp4');
    final retry=convertible && error!=null;
    final ext=format.toUpperCase();
    final mark=_recordingMark(context,widget.s.library,item);
    return Card(
      key:ValueKey('recorder-file-'+item.id),
      child: Column(
        children: [
          _RecordingHeader(
            key:ValueKey((item.id,item.roomKey,item.created,item.size,item.modified,item.importIdentity,
                item.incomplete,item.recovered,item.recoveryBytes,item.transcript,jobs.needsExport(item),
                jobs.storage?.folderPath)),
            tv:widget.s.televisionLayout,
            leading: Icon(video?Icons.movie_outlined:AstraIcons.listen),
            title:item.name,
            subtitle:[if(item.importedName.isNotEmpty) item.importedName,
              item.created.toLocal().toString().split('.').first,_bytes(item.size)].join(' · '),
            open:()=>_fileAction('play',item),
            onSelected:(v)=>_fileAction(v,item),
            items:[
                PopupMenuItem(value:'subtitles',enabled:!locked,child:const Text('生成双语字幕 (.srt)')),
                PopupMenuItem(value:'export',enabled:!locked,child:const AstraText('导出原文件')),
                if (convertible)
                  PopupMenuItem(value: 'convert', child: AstraText(retry?'重试转封装':'另存为 MP4')),
                if (!changing)
                  const PopupMenuItem(value: 'delete', child: Text('删除文件')),
            ],
          ),
          Builder(
            builder: (ctx) {
              final trHost = _translationFor(widget.s);
              Widget buildCard(RecordingSubtitleJobState? job) =>
                  RecordingSubtitleCardSection(
                    job: _toUiRecordingSubtitleView(item.id, job),
                    onStartConfigure: () => unawaited(
                      _openRecordingSubtitleConfig(context, widget.s, item),
                    ),
                    onPause: () =>
                        unawaited(trHost.pauseRecordingSubtitleJob(item.id)),
                    onResume: () =>
                        unawaited(trHost.resumeRecordingSubtitleJob(item.id)),
                    onCancel: () =>
                        unawaited(trHost.cancelRecordingSubtitleJob(item.id)),
                    onRetry: () =>
                        unawaited(trHost.retryRecordingSubtitleJob(item.id)),
                    onOpenFolder: job == null
                        ? null
                        : () => unawaited(() async {
                            final ok = await trHost.openRecordingSubtitleFolder(
                              job,
                            );
                            if (mounted && !ok) {
                              notice(context, '未找到已生成的字幕文件目录');
                            }
                          }()),
                    onShareSubtitles: job == null
                        ? null
                        : () => unawaited(() async {
                            final files = job.fileResults.where(
                              (f) => f.succeeded && f.outputPath.isNotEmpty,
                            ).toList();
                            if (files.isEmpty) return;
                            final chosen = files.length == 1 ? files.single :
                                await showDialog<RecordingSubtitleFileResult>(
                                  context: context,
                                  builder: (dialog) => SimpleDialog(
                                    title: const Text('选择要导出的字幕'),
                                    children: [
                                      for (final file in files)
                                        SimpleDialogOption(
                                          onPressed: () => Navigator.pop(dialog, file),
                                          child: Text(_basename(file.outputPath)),
                                        ),
                                    ],
                                  ),
                                );
                            if (!mounted || !context.mounted || chosen == null ||
                                trHost.recordingSubtitleJob(item.id)?.jobId != job.jobId) return;
                            final ok = await trHost.shareRecordingSubtitles(
                              job.copyWith(fileResults: [chosen]),
                            );
                            if (mounted && context.mounted) {
                              notice(context, ok ? '已导出 ${_basename(chosen.outputPath)}' : '字幕未导出');
                            }
                          }()),
                    onViewDetail: () {
                      final reason = job?.errorMessage.isNotEmpty == true
                          ? job!.errorMessage
                          : job?.phase == RecordingSubtitlePhase.preempted
                          ? '录制结束后会核对成片并继续生成字幕。'
                          : '独立双语字幕后处理任务，不影响原录播视频成片。';
                      notice(context, reason);
                    },
                  );
              // P1-7 & P1-4: Gate StreamBuilder outside so idle/terminal cards hold 0
              // stream subscriptions while still displaying completed/failed/cancelled results!
              return ValueListenableBuilder<bool>(
                valueListenable: trHost.recordingJobsActiveListenable,
                builder: (ctx, hasJobs, _) {
                  if (!hasJobs) {
                    return buildCard(trHost.recordingSubtitleJob(item.id));
                  }
                  return StreamBuilder<void>(
                    stream: trHost.changes,
                    builder: (ctx, _) =>
                        buildCard(trHost.recordingSubtitleJob(item.id)),
                  );
                },
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 12, 8),
            child: Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              if (_acting.contains(take) && !busy)
                const Padding(padding:EdgeInsets.only(bottom:6),child:LinearProgressIndicator()),
              if (mark!=null)
                Padding(padding:const EdgeInsets.only(bottom:6),child:Text(mark,
                  style:Theme.of(context).textTheme.bodySmall)),
              if (item.recovered || item.recoveryBytes>0)
                Padding(padding:const EdgeInsets.only(bottom:6),
                  child:AstraText(item.recovered?'来自中断录制，尾部可能不完整':'仅恢复完整片段，原片保留',
                    style:Theme.of(context).textTheme.bodySmall)),
              if (item.importIdentity!=null)
                Padding(padding:const EdgeInsets.only(bottom:4),child:AstraText('旧版录制副本',
                    style:Theme.of(context).textTheme.bodySmall)),
              if (item.transcript case final log?) _transcriptRow(item,log),
              if (error!=null && !busy)
                Semantics(liveRegion:true,child:Padding(
                  padding:const EdgeInsets.only(bottom:6),
                  child:AstraText(error,style:TextStyle(color:Theme.of(context).colorScheme.error)),
                )),
              OverflowBar(alignment:MainAxisAlignment.spaceBetween,spacing:6,children:[
                Semantics(liveRegion:busy,child:busy
                    ? AstraText(jobs.processing(item)?'正在转封装':'等待转封装')
                    : retry
                        ? const AstraText('原片已保留')
                        : jobs.automaticExport && jobs.needsExport(item)
                            ? const AstraText('等待转封装')
                            : item.incomplete?Text(ClientWords.of(context,'中断原片')+' · '+ext):Text(ext)),
                if (retry)
                  IconButton(icon:const Icon(AstraIcons.refresh),
                      tooltip:ClientWords.of(context,'重试转封装'),
                      onPressed:()=>_fileAction('convert',item)),
                FilledButton.tonal(
                  onPressed: locked?null:() => _fileAction('play', item),
                  child: const AstraText('播放'),
                ),
              ]),
            ]),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream: jobs.changes,
    builder: (ctx, _) {
      final files=jobs.files;
      final folder=jobs.storage?.folderPath;
      if (!identical(files,_indexed) || _indexedFolder!=folder) {
        _indexedFolder=folder;
        _indexed=files;
        _byId..clear()..addEntries(files.map((file)=>MapEntry(file.id,file)));
        _usedBytes=jobs.usedBytes;
        _scanFailed=false;
      }
      int timestamp(RecordTask task)=>(task.started??task.failedAt??_byId[task.lastFile]?.created)
          ?.microsecondsSinceEpoch??0;
      final cards=jobs.tasks.toList()..sort((a,b) {
        final rank=_recordRank(a).compareTo(_recordRank(b));
        if (rank!=0) return rank;
        final recent=timestamp(b).compareTo(timestamp(a));
        return recent!=0?recent:b.room.id.key.compareTo(a.room.id.key);
      });
      final groups = <String, List<RecordTask>>{
        '全部': cards,
        for (final key in const ['录制中','正在保存','排队中','重试中','待开播','已保存','异常','已暂停'])
          key:<RecordTask>[],
      };
      for (final item in cards) { groups[_recordGroup(item)]!.add(item); }
      if (_initialFilter && cards.isNotEmpty) {
        _initialFilter=false;
        if (groups['待开播']!.length==cards.length) {
          _waitingDefault=true;
          filter='待开播';
        }
      }
      if (_waitingDefault && (groups['待开播']!.length!=cards.length || cards.isEmpty)) {
        _waitingDefault=false;
        filter='全部';
      }
      final list=groups[filter]!;
      final used=_usedBytes;
      final limit=jobs.policy.number('maxCacheMB')*1024*1024;
      final count = saved ? files.length : list.length;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child:CustomScrollView(
          key:PageStorageKey(saved?'recorder-files':'recorder-tasks'),
          primary:false,slivers:[
          SliverToBoxAdapter(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            row([
              for (final pair in [(false, '任务'), (true, '已保存文件')])
                ChoiceChip(
                  key:ValueKey(pair.$1?'recorder-saved-tab':'recorder-tasks-tab'),
                  autofocus:widget.s.televisionLayout && saved==pair.$1,
                  selected: saved == pair.$1,
                  label: AstraText(pair.$2),
                  onSelected: (_) => _selectFiles(pair.$1),
                ),
              if (saved) IconButton(key:const ValueKey('recorder-refresh-files'),
                  tooltip:ClientWords.of(ctx,'刷新'),icon:const Icon(AstraIcons.refresh),
                  onPressed:_reading || jobs.importing?null:_refreshFiles),
              if (saved && jobs.older!=null)
                TextButton.icon(icon:const Icon(Icons.drive_file_move_outlined),
                  label:AstraText(jobs.importing?'正在导入…':'导入旧版录制'),
                  onPressed:jobs.importing?null:()=>_olderRecordings(context,widget.s)),
            ]),
            if (saved && _reading) Semantics(liveRegion:true,child:const Column(children:[
              LinearProgressIndicator(),AstraText('正在读取录制文件…'),
            ])),
            if (saved && _scanFailed)
              TextButton.icon(onPressed:_refreshFiles,icon:const Icon(AstraIcons.refresh),
                label:const AstraText('录制文件列表读取失败，请重试')),
            if (jobs.storage!=null && (saved || jobs.cleanupAllowed && limit>0 && used>=limit*.9))
              InkWell(onTap:()=>_openRecordOptions(context,widget.s,target:'used'),child:Padding(
                padding:const EdgeInsets.symmetric(vertical:6),child:Column(
                  crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                    Wrap(spacing:6,runSpacing:2,children:[
                      Text(ClientWords.of(ctx,'当前目录占用')),
                      Text(_bytes(used)+(jobs.cleanupAllowed?' / '+_bytes(limit):'')),
                      if (!jobs.cleanupAllowed) const AstraText('自动清理已关闭'),
                    ]),
                    if (jobs.cleanupAllowed && limit>0) ...[
                      const SizedBox(height:5),
                      LinearProgressIndicator(value:(used/limit).clamp(0.0,1.0).toDouble(),
                        semanticsLabel:ClientWords.of(ctx,'当前目录占用')),
                      AstraText('超过上限后优先清理当前目录中最早完成的录制',style:Theme.of(ctx).textTheme.bodySmall),
                    ],
                  ]))),
            if(jobs.backgroundWarning case final warning?)
              Text(warning,maxLines:2,overflow:TextOverflow.ellipsis,
                style:TextStyle(color:Theme.of(ctx).colorScheme.error)),
            if(jobs.recoveryWarning case final message?)
              AstraText(message,style:TextStyle(color:Theme.of(ctx).colorScheme.error)),
            if(jobs.storageWarning case final alert?)
              AstraText(alert,style:TextStyle(color:Theme.of(ctx).colorScheme.error)),
            if(!saved && !jobs.policy.polling && cards.any((t)=>t.automatic))
              ListTile(leading:const Icon(Icons.notifications_paused_outlined),
                title:const AstraText('开播检测已暂停'),
                trailing:TextButton(onPressed:() {
                  widget.s.library.setPreference('enable_polling',true);
                  jobs.optionsChanged('enable_polling');
                },child:const AstraText('开启检测'))),
            if (!saved)
              row([
                for (final e in groups.entries)
                  if (e.key!=_states[RecordPhase.stopping] || e.value.isNotEmpty || filter==e.key)
                  ChoiceChip(
                    key:ValueKey('recorder-filter-'+(switch(e.key) {
                      '全部'=>'all','录制中'=>'active','正在保存'=>'finalizing','排队中'=>'queued',
                      '重试中'=>'retry','待开播'=>'waiting','已保存'=>'saved','异常'=>'failed',_=>'idle',
                    })),
                    selected: filter == e.key,
                    label: Text(ClientWords.of(ctx,e.key)+' '+e.value.length.toString()),
                    onSelected: (_) => setState(() {filter=e.key;_waitingDefault=false;_initialFilter=false;}),
                  ),
              ]),
          ])),
          if (count==0 && !(saved && (_reading || _scanFailed)))
            SliverToBoxAdapter(child:Padding(padding:const EdgeInsets.symmetric(vertical:28),child:empty())),
          if (count>0)
            SliverPadding(padding:const EdgeInsets.only(top:8,bottom:100),
              sliver:SliverLayoutBuilder(builder:(ctx,c) {
                final minimum=math.max(400.0,MediaQuery.textScalerOf(ctx).scale(224));
                final columns=((c.crossAxisExtent+12)/(minimum+12)).floor().clamp(1,4);
                return SliverList.builder(itemCount:(count/columns).ceil(),itemBuilder:(_,i)=>Row(
                  crossAxisAlignment:CrossAxisAlignment.start,children:[
                    for(int j=i*columns;j<(i+1)*columns;j++)
                      Expanded(child:j>=count?const SizedBox.shrink():saved?file(files[j]):task(list[j])),
                  ]));
              })),
          ],
        ),
      );
    },
  );
}
