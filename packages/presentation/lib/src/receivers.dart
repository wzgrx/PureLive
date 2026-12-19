part of '../astra_presentation.dart';

// A selection is a record of the last request, not proof of rendered video.
// Keep receiver controls available even when a new room hasn't loaded yet.
typedef _CastSelection = ({CastTarget target,Room source,String name,bool attached});

class _ReceiverSheet extends StatefulWidget {
  const _ReceiverSheet({
    required this.plan,required this.stream,required this.current,required this.change,
    required this.samePlayback,required this.detailed,
  });
  final CastPlan? plan;
  final Stream<List<CastTarget>> Function() stream;
  final _CastSelection? current;
  final ValueChanged<_CastSelection?> change;
  final bool Function() samePlayback;
  final bool detailed;
  @override
  State<_ReceiverSheet> createState() => _ReceiverSheetState();
}

class _ReceiverSheetState extends State<_ReceiverSheet> {
  late CastPlan? plan=widget.plan;
  List<CastTarget> targets=const [];
  StreamSubscription<List<CastTarget>>? subscription;
  late _CastSelection? selected=widget.current;
  bool finding=false,acting=false;
  String status='',error='',discoveryError='';
  String? pauseFailed;
  late final AppLifecycleListener lifecycle;
  int revision=0,intent=0;

  @override
  void initState() {
    super.initState();
    lifecycle=AppLifecycleListener(onPause:_cancel,onHide:_cancel);
    if (plan?.available==true) _start();
  }

  void _cancel() {
    intent++;
    revision++;
    unawaited(subscription?.cancel());
    subscription=null;
    if (mounted) setState(() {finding=false;targets=const [];});
  }

  @override
  void dispose() {
    intent++;
    revision++;
    unawaited(subscription?.cancel());
    lifecycle.dispose();
    super.dispose();
  }

  void _start() {
    if (plan?.available!=true || finding) return;
    final ticket=++revision;
    setState(() { discoveryError=''; targets=const []; finding=true; });
    subscription=widget.stream().listen((snapshot) {
      if (mounted && ticket==revision) setState(()=>targets=snapshot);
    },onError:(Object e) {
      if (mounted && ticket==revision) {
        setState(()=>discoveryError=e is Failure?e.description:'操作未完成，请稍后重试');
      }
    },onDone:() {
      if (mounted && ticket==revision) setState(()=>finding=false);
    });
  }

  Future<void> _run(Future<void> Function(int) action) async {
    if (acting) return;
    final ticket=++intent;
    setState(() { acting=true; error=''; status=''; pauseFailed=null; });
    try {
      await action(ticket);
    } catch (e) {
      if (mounted && ticket==intent) {
        setState(()=>error=e is Failure?e.description:'操作未完成，请稍后重试');
      }
    } finally {
      if (mounted) setState(()=>acting=false);
    }
  }

  bool _current(int ticket) {
    if (!mounted || ticket!=intent || ModalRoute.of(context)?.isCurrent!=true) return false;
    if (!widget.samePlayback()) throw const Failure(Problem.cancelled,'请刷新房间后重新投屏');
    return true;
  }

  void _select(CastPlan next) {
    setState(() { plan=next; error=''; status=''; });
    if (next.available && targets.isEmpty) _start();
  }

  Future<void> _variant(CastPlan before,String key,bool quality) => _run((ticket) async {
    if (!_current(ticket)) return;
    final next=await before.variant(key,quality:quality);
    if (_current(ticket)) _select(next);
  });

  Future<bool> _confirm(CastTarget device,CastPlan choice,{required bool replace,CastTarget? previous}) async {
    final line=choice.line;
    return await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(device.title),scrollable:true,
      content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(device.address+' · '+_qualityText(ctx,line.quality)),
        const SizedBox(height:12),
        if (replace) const AstraText('停止设备当前播放并替换？')
        else const AstraText('设备将直接读取可能含临时参数的媒体链接。请仅投屏到可信设备。'),
        if (line.headers.isNotEmpty) const AstraText('此线路需要请求头，设备可能播不了。'),
        if (previous!=null) AstraText('将先暂停「{device}」上的播放。',args:{'device':previous.title}),
      ]),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:AstraText(replace?'替换':'投屏')),
      ],
    ))==true;
  }

  void _checkPanel(int ticket) {
    if (!mounted || ticket!=intent || ModalRoute.of(context)?.isCurrent!=true) {
      throw const Failure(Problem.cancelled,'请刷新房间后重新投屏');
    }
  }

  void _record(_CastSelection? selection) {
    widget.change(selection);
    setState(()=>selected=selection);
  }

  Future<void> _cast(CastTarget device) => _run((ticket) async {
    final start=plan;
    if (start==null || !_current(ticket)) return;
    var choice=start;
    final prior=selected;
    final previous=prior!=null && prior.attached &&
        prior.target.receiverId!=device.receiverId?prior.target:null;
    void check() {
      _checkPanel(ticket);
      if (!widget.samePlayback()) throw const Failure(Problem.cancelled,'请刷新房间后重新投屏');
      if (!targets.contains(device)) throw const Failure(Problem.unavailable,'设备已离线，请刷新设备');
    }
    for (final replace in const [false,true]) {
      if (!await _confirm(device,choice,replace:replace,previous:replace?null:previous)) return;
      check();
      final next=await choice.ready();
      check();
      final source=next.media.room;
      final label=CastPlan.receiverTitle(source);
      setState(()=>plan=next);
      if (choice.line.headers.isEmpty && next.line.headers.isNotEmpty) {
        throw const Failure(Problem.unavailable,'原画质或线路已变化，请重新选择');
      }
      choice=next;
      if (!replace && previous!=null) {
        try {
          await previous.command(CastCommand.pause,check:check);
          check();
          setState(()=>status='已暂停');
        } on Failure catch (e) {
          if (e.kind==Problem.cancelled) rethrow;
          check();
          setState(()=>pauseFailed=previous.title);
        }
      }
      check();
      void validLine() {
        check();
        if (choice.line.validity?.expired(DateTime.now())==true) {
          throw const Failure(Problem.unavailable,'请刷新房间后重新投屏');
        }
      }
      try {
        validLine();
        await device.load(choice.line.uri,label,replace:replace,check:validLine,
          stopped:() {
            if (selected?.target.receiverId==device.receiverId) _record(null);
          },
          assigned:() {
            // Keep manual controls if Play fails after SetAVTransportURI.
            _record((target:device,source:source,name:label,attached:false));
            setState(()=>status='');
          });
      } on ReceiverOccupied {
        if (replace) rethrow;
        check();
        continue;
      }
      check();
      _record((target:device,source:source,name:label,attached:true));
      setState(()=>status='请求已发送，请查看接收设备');
      return;
    }
  });

  Future<void> _control(CastCommand action) => _run((ticket) async {
    final prior=selected;
    if (prior==null) return;
    void check()=>_checkPanel(ticket);
    final out=await prior.target.command(action,check:check);
    check();
    final attached=switch(action) {
      CastCommand.stop=>false,
      CastCommand.state=>switch(out) {
        'PLAYING' || 'PAUSED_PLAYBACK'=>true,
        'STOPPED' || 'NO_MEDIA_PRESENT'=>false,
        _=>prior.attached,
      },
      _=>true,
    };
    final next=action==CastCommand.stop ? null :
        (target:prior.target,source:prior.source,name:prior.name,attached:attached);
    _record(next);
    setState(() {
      status=switch(action) {
        CastCommand.stop=>'已停止',
        CastCommand.play || CastCommand.pause=>'请求已发送，请查看接收设备',
        CastCommand.state=>const {'PLAYING':'正在播放','PAUSED_PLAYBACK':'已暂停','STOPPED':'已停止',
          'NO_MEDIA_PRESENT':'暂无媒体','TRANSITIONING':'加载中…'}[out] ?? '状态未知',
      };
    });
  });

  Widget _chip(String label,bool active,VoidCallback choose)=>ChoiceChip(
    label:Text(label,maxLines:2,overflow:TextOverflow.ellipsis),selected:active,
    onSelected:acting?null:(on) { if (on) choose(); },
  );

  String _route(int n,String details) {
    final text=ClientWords.of(context,'线路 {index}',args:{'index':n+1});
    return widget.detailed && details.isNotEmpty?text+' · '+details:text;
  }

  List<Widget> _choices(CastPlan choice) {
    final info=choice.media,lines=info.lines,index=choice.index;
    final qualities=QualityOrder.groups(lines,choice.codec,selected:index);
    final matching=[for(final (i,line) in lines.indexed) if(line.sameTier(lines[index])) i];
    final levels=choice.remoteLevels?info.levels.length:qualities.length;
    return [
      if (levels>1) Wrap(spacing:6,children:[
        if (choice.remoteLevels)
          for (final entry in info.levels.entries)
            _chip(_qualityText(context,entry.value),entry.key==info.currentLevel,()=>_variant(choice,entry.key,true))
        else for (final i in qualities.values)
          _chip(_qualityText(context,QualityOrder.caption(lines,i)),i==index,
              ()=>_select(choice.local(QualityOrder.switchTier(lines,index,i)))),
      ]),
      Wrap(spacing:6,children:[
        if (choice.remoteRoutes)
          for (final (n,entry) in info.routes.entries.indexed)
            _chip(_route(n,entry.value),entry.key==info.currentRoute,()=>_variant(choice,entry.key,false))
        else for (final (n,i) in matching.indexed)
          _chip((levels>1?'':_qualityText(context,lines[i].quality)+' · ')+_route(n,lines[i].label),
              index==i,()=>_select(choice.local(i))),
      ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final choice=plan;
    final accent=Theme.of(context).colorScheme.error;
    return SafeArea(child:ListView(shrinkWrap:true,padding:const EdgeInsets.fromLTRB(18,8,18,22),children:[
      Row(children:[
        Expanded(child:AstraText('DLNA 投屏',style:Theme.of(context).textTheme.titleLarge)),
        IconButton(tooltip:ClientWords.of(context,'关闭'),onPressed:()=>Navigator.pop(context),
            icon:const Icon(Icons.close)),
      ]),
      if (choice!=null) ...[
        const AstraText('选择同一网络的设备。画质和线路仅用于投屏。'),
        ..._choices(choice),
      ],
      if (selected case final prior?) ...[
        ListTile(contentPadding:EdgeInsets.zero,
          leading:Icon(prior.attached?AstraIcons.castActive:AstraIcons.cast),
          title:Text(prior.target.title),subtitle:Text([
            if (prior.name.isNotEmpty) prior.name,
            prior.target.address,
          ].join('\n'),maxLines:3,overflow:TextOverflow.ellipsis)),
        Wrap(spacing:8,children:[for (final pair in const {
          CastCommand.play:'播放',CastCommand.pause:'暂停',CastCommand.state:'查询状态',CastCommand.stop:'停止投屏',
        }.entries) TextButton(onPressed:acting?null:()=>_control(pair.key),child:AstraText(pair.value))]),
      ],
      if (pauseFailed case final name?)
        AstraText('请检查「{device}」是否已暂停。',args:{'device':name},style:TextStyle(color:accent)),
      if (status.isNotEmpty) AstraText(status),
      if (finding || acting) const LinearProgressIndicator(),
      if (error.isNotEmpty) AstraText(error,style:TextStyle(color:accent)),
      if (choice==null) const AstraText('请刷新房间后重新投屏')
      else if (!choice.available) const AstraText('当前线路不支持投屏')
      else ...[
        for (final device in targets)
          ListTile(key:ValueKey(device.receiverId),leading:const Icon(Icons.tv),
            title:Text(device.title,maxLines:2,overflow:TextOverflow.ellipsis),subtitle:Text(device.address),
            trailing:const Icon(Icons.chevron_right),onTap:acting?null:()=>_cast(device)),
        if (discoveryError.isNotEmpty) AstraText(discoveryError,style:TextStyle(color:accent))
        else if (!finding && targets.isEmpty) const AstraText('未发现设备，请检查同一网络下的 DLNA 服务'),
        TextButton.icon(onPressed:finding || acting?null:_start,
          icon:Icon(finding?AstraIcons.refreshActive:AstraIcons.refresh),
          label:AstraText(finding?'正在搜索':'刷新设备')),
      ],
    ]));
  }
}
