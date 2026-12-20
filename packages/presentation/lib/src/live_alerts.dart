part of '../astra_presentation.dart';

Json _alertSnapshot(Library store)=>{for (final key in const [
  'liveAlertEnabled','liveAlertBackground','liveAlertRoomKeys','liveAlertTagIds',
]) key:store.preference(key)};

/// A direct selection and coverage by a tag are independent. Never present
/// removing a direct selection as muting a room that still matches a tag.
class _RoomAlertSwitch extends StatefulWidget {
  const _RoomAlertSwitch(this.services,this.room,{super.key});
  final Services services;
  final Room room;
  @override State<_RoomAlertSwitch> createState()=>_RoomAlertSwitchState();
}

class _RoomAlertSwitchState extends State<_RoomAlertSwitch> {
  bool busy=false;
  Library get store=>widget.services.library;

  Future<void> _toggle(bool value) async {
    if (busy) return;
    final service=widget.services.alerts;
    final id=FollowIdentity.followKey(store,widget.room);
    if (service==null || !alertEligible(widget.room) || !store.follows(id)) return;
    final expected=_alertSnapshot(store);
    final enabled=expected['liveAlertEnabled']==true;
    final own=alertNames(store,'liveAlertRoomKeys');
    final tags=alertNames(store,'liveAlertTagIds');
    if ((enabled && own.contains(id.key))==value) return;
    final view=AlertSelectionView(store);
    final before=enabled?view.select(roomIds:own,tagIds:tags).map((r)=>r.id).toSet():<RoomId>{};
    if (value) {own.add(id.key);} else {own.remove(id.key);}
    final after=view.select(roomIds:own,tagIds:tags).map((r)=>r.id).toSet();
    final last=!value && own.isEmpty && tags.isEmpty;
    final lost=before.difference(after).length;
    var nextEnabled=true;
    setState(()=>busy=true);
    try {
      String label(String text)=>ClientWords.of(context,text);
      if (last || value && lost>0) {
        final answer=await _systemChoice(context,widget.services.televisionLayout,
            label(last?'移除最后一个单独提醒？':'只提醒这位主播？'),
            [label('取消'),label(last?'暂停提醒':'仅此主播'),if(last) label('全部关注')],
            selected:0,info:ClientWords.of(context,
              last?'选择全部关注后，将提醒 {count} 位主播。':'其他 {count} 位主播将不再提醒。',
              args:{'count':last?after.length:lost}));
        if (!mounted || answer!=1 && !(last && answer==2)) return;
        nextEnabled=!last || answer==2;
      }
      if (value && !await service.permission(request:true)) {
        if (mounted) notice(context,label('请在系统设置中允许开播提醒'));
        return;
      }
      if (!mounted) return;
      // A permission sheet or TV prompt can outlive its originating room.
      final verified=AlertSelectionView(store);
      final latest=verified.select(roomIds:own,tagIds:tags).map((r)=>r.id).toSet();
      final previous=enabled?verified.select().map((r)=>r.id).toSet():<RoomId>{};
      if (before.length!=previous.length || !before.containsAll(previous) ||
          FollowIdentity.followKey(store,widget.room)!=id || !store.follows(id) || after.length!=latest.length ||
          !after.containsAll(latest) || !replacePreferenceGroup(store,expected,{
            'liveAlertEnabled':nextEnabled,'liveAlertRoomKeys':own.toList(),
          })) {
        notice(context,label('提醒范围已变化，请重新选择'));
        return;
      }
      await service.sync();
    } catch (e) {
      if (mounted) notice(context,ClientWords.of(context,
          e is Failure?e.description:'提醒设置保存失败'));
    } finally {
      if (mounted) setState(()=>busy=false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final id=FollowIdentity.followKey(store,widget.room);
    if (widget.services.alerts==null || !alertEligible(widget.room) || !store.follows(id)) {
      return const SizedBox.shrink();
    }
    final enabled=store.preference('liveAlertEnabled')==true;
    final own=alertNames(store,'liveAlertRoomKeys'),tags=alertNames(store,'liveAlertTagIds');
    final on=enabled && own.contains(id.key);
    final viaTag=enabled && tags.isNotEmpty && store.tagsFor(id).any(tags.contains);
    final hint=!enabled?'开播提醒已关闭':viaTag?'标签也会提醒这位主播':
        own.isEmpty && tags.isEmpty?'目前提醒全部关注':on?'已开启':'已关闭';
    final icon=on?Icons.notifications_active_outlined:Icons.notifications_none_rounded;
    if (widget.services.televisionLayout) {
      final label=ClientWords.of(context,'单独开播提醒');
      final scope=hint=='已开启' || hint=='已关闭'?'':' · '+ClientWords.of(context,hint);
      return ColoredBox(color:_tvPanel,child:_TvRow(label+scope,
          ()=>_toggle(!on),enabled:!busy,icon:icon,toggled:on));
    }
    return SwitchListTile(
      secondary:Icon(icon,color:on?Theme.of(context).colorScheme.primary:null),
      title:const AstraText('单独开播提醒'),subtitle:AstraText(hint),
      value:on,onChanged:busy?null:_toggle,
    );
  }
}

class _AlertsPage extends StatefulWidget {
  const _AlertsPage(this.s);
  final Services s;
  @override
  State<_AlertsPage> createState()=>_AlertsPageState();
}

class _AlertsPageState extends State<_AlertsPage> {
  static const _scopeExplanation='提醒所选标签与单独选择的房间。两项都留空时覆盖全部支持的关注。';
  Library get store=>widget.s.library;
  LiveAlerts get delivery=>widget.s.alerts!;
  bool busy=false, granted=false;
  int _permissionTicket=0;
  String? error;
  late final AppLifecycleListener lifecycle;
  @override
  void initState() {
    super.initState();
    lifecycle=AppLifecycleListener(onResume:()=>_permission());
    unawaited(_permission());
  }
  Future<void> _permission() async {
    final ticket=++_permissionTicket;
    final value=await delivery.permission();
    if (!mounted || busy || ticket!=_permissionTicket) return;
    final restored=!granted && value && store.preference('liveAlertEnabled')==true;
    if (value && error=='请在系统设置中允许开播提醒') error=null;
    setState(()=>granted=value);
    if (restored) {
      try {
        await delivery.sync();
        if (mounted && !busy && ticket==_permissionTicket) setState(()=>error=null);
      } catch (e) {
        if (mounted && !busy && ticket==_permissionTicket) {
          setState(()=>error=e is Failure?e.description:'暂未连接通知服务');
        }
      }
    }
  }
  @override
  void dispose() { lifecycle.dispose(); super.dispose(); }

  Future<void> _write(String key,Object value,{Json? expected}) async {
    if(busy) return;
    _permissionTicket++;
    final before=expected??_alertSnapshot(store);
    setState(() { busy=true; error=null; });
    try {
      if(key=='liveAlertEnabled' && value==true) {
        granted=await delivery.permission(request:true);
        if (!mounted) return;
        if(!granted) {error='请在系统设置中允许开播提醒'; return;}
      }
      if (!replacePreferenceGroup(store,before,{key:value})) {
        error='提醒范围已变化，请重新选择';
        return;
      }
      await delivery.sync();
    } catch(e) {
      error=e is Failure ? e.description:'提醒设置保存失败';
    } finally { if(mounted) setState(()=>busy=false); }
  }

  Future<void> _settings() async {
    final access=delivery;
    if (busy || access is! BackgroundAccess) return;
    try {
      final path=await (access as BackgroundAccess).openBackgroundPage('alertChannel');
      if (!mounted || path!='unavailable') return;
    } catch (_) {
      if (!mounted) return;
    }
    notice(context,ClientWords.of(context,'请在系统设置中允许开播提醒'));
  }

  Future<void> _choose({required bool groups}) async {
    final key=groups?'liveAlertTagIds':'liveAlertRoomKeys';
    final expected=_alertSnapshot(store);
    final preview=AlertSelectionView(store);
    final candidates=preview.rooms;
    final labels=groups?preview.labels:const <String,List<String>>{};
    final totals=groups?_tagCounts(candidates,labels):const <String,int>{};
    final before=preview.select().map((r)=>r.id.key).toSet();
    final other=alertNames(store,groups?'liveAlertRoomKeys':'liveAlertTagIds');
    final entries=groups
        ? {for(final tag in _knownTags(store,labels).keys)
            tag:tag+' · '+ClientWords.of(context,'共 {count} 个房间',args:{'count':totals[tag]??0})}
        : {for(final room in candidates) room.id.key:room.name};
    final keys=entries.keys.toList();
    final chosen=alertNames(store,key).intersection(keys.toSet());
    if(entries.isEmpty) {
      notice(context,ClientWords.of(context,groups?'请先为关注的主播添加标签':'还没有可提醒的直播间'));
      return;
    }
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(
      builder:(ctx,change)=>AlertDialog(
        title:AstraText(groups?'按标签选择':'单独选择房间'),
        content:SizedBox(width:420,height:360,child:ListView.builder(
          itemCount:entries.length,itemBuilder:(_,i) {
            final id=keys[i];
            return CheckboxListTile(
              title:Text(entries[id]!,maxLines:2,overflow:TextOverflow.ellipsis),
              subtitle:groups?null:Text(id,maxLines:1,overflow:TextOverflow.ellipsis),
              value:chosen.contains(id),
              onChanged:(checked)=>change(() { if (checked==true) { chosen.add(id); } else { chosen.remove(id); } }),
            );
          })),
        actions:[
          TextButton(onPressed:()=>change(chosen.clear),child:const AstraText('清空')),
          TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const AstraText('取消')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(ClientWords.of(context,'保存')+' ('+chosen.length.toString()+')')),
        ],
      )));
    if (!mounted || ok!=true) return;
    final next=preview.select(roomIds:groups?other:chosen,tagIds:groups?chosen:other)
        .map((r)=>r.id.key).toSet();
    final lost=before.difference(next).length;
    final all=chosen.isEmpty && other.isEmpty;
    if (lost>0 || all && next.difference(before).isNotEmpty) {
      final answer=await _systemChoice(context,widget.s.televisionLayout,
          ClientWords.of(context,'开播提醒'),
          [ClientWords.of(context,'取消'),ClientWords.of(context,all?'全部关注':'保存选择')],
          selected:0,info:ClientWords.of(context,'当前 {before} 位，保存后 {after} 位。',
              args:{'before':before.length,'after':next.length})+'\n'+
            (lost==0?ClientWords.of(context,_scopeExplanation):
              ClientWords.of(context,'其他 {count} 位主播将不再提醒。',args:{'count':lost})));
      if (!mounted || answer!=1) return;
    }
    // Tag changes or unfollows while the dialog was open invalidate
    // the scope preview even when the two preference keys are unchanged.
    final verification=AlertSelectionView(store);
    final latest=verification.select(roomIds:groups?null:chosen,tagIds:groups?chosen:null)
        .map((r)=>r.id.key).toSet();
    final existing=verification.select().map((r)=>r.id.key).toSet();
    final available=groups?_knownTags(store,verification.labels).keys.toSet():
        verification.rooms.map((r)=>r.id.key).toSet();
    if (!available.containsAll(chosen) || latest.length!=next.length || !latest.containsAll(next) ||
        existing.length!=before.length || !existing.containsAll(before)) {
      setState(()=>error='提醒范围已变化，请重新选择');
      return;
    }
    await _write(key,chosen.toList(),expected:expected);
  }

  @override
  Widget build(BuildContext context) {
    final enabled=store.preference('liveAlertEnabled')==true;
    final selection=alertSelection(store);
    return Scaffold(appBar:AppBar(title:const AstraText('开播提醒')),body:SafeArea(child:ListView(children:[
      if (busy) const LinearProgressIndicator(),
      SwitchListTile(autofocus:true,title:const AstraText('关注主播开播时通知我'),
        subtitle:AstraText(granted?'首次检查和手动刷新只记录状态。':'请在系统设置中允许开播提醒'),
        value:enabled,onChanged:busy?null:(v)=>_write('liveAlertEnabled',v)),
      if(enabled && !granted)
        ListTile(leading:const Icon(Icons.notifications_off_outlined),title:const AstraText('请求通知权限'),
          onTap:busy?null:()=>_write('liveAlertEnabled',true)),
      if(!granted && delivery is BackgroundAccess && (enabled || error!=null))
        ListTile(leading:const Icon(Icons.settings_outlined),title:const AstraText('打开系统设置'),
          onTap:busy?null:_settings),
      if (enabled && (!FollowWork.automaticAllowed(store) || store.preference('autoRefreshFavorite')!=true))
        const Padding(padding:EdgeInsets.fromLTRB(16,4,16,8),child:AstraText(
          '关注自动刷新关闭时，前台每 15 分钟检查一次提醒范围。')),
      if(error!=null) Padding(padding:const EdgeInsets.all(16),
          child:AstraText(error!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
      SwitchListTile(title:const AstraText('后台检查'),value:store.preference('liveAlertBackground')!=false,
        subtitle:const AstraText('由 Android 安排，间隔至少 15 分钟。每次轮换检查最多 20 个房间，只读取公开状态，可能延迟。'),
        onChanged:!enabled || busy?null:(v)=>_write('liveAlertBackground',v)),
      const Divider(),
      ListTile(title:AstraText('共 {count} 个房间',args:{'count':selection.length}),
        subtitle:const AstraText(_scopeExplanation)),
      for (final entry in const [('liveAlertTagIds','按标签选择'),('liveAlertRoomKeys','单独选择房间')])
        ListTile(title:AstraText(entry.$2),subtitle:AstraText('已选择 {count} 项',args:{'count':alertNames(store,entry.$1).length}),
          trailing:const Icon(Icons.chevron_right),onTap:busy?null:()=>_choose(groups:entry.$1=='liveAlertTagIds')),
    ])));
  }
}

/// Leave the page and navigation mounted while reserving a row above them.
class _LiveNoticeHost extends StatefulWidget {
  const _LiveNoticeHost(this.s,this.enter,{required this.child});
  final Services s;
  final ValueChanged<String> enter;
  final Widget child;
  @override
  State<_LiveNoticeHost> createState()=>_LiveNoticeHostState();
}

class _LiveNoticeHostState extends State<_LiveNoticeHost> {
  StreamSubscription<Room>? subscription;
  StreamSubscription<void>? selection;
  Timer? timeout;
  late final AppLifecycleListener listener;
  Room? room;
  String? relocation;
  Timer? relocationTimeout;

  @override
  void initState() {
    super.initState();
    relocation=widget.s.desktop?.takeRelocation();
    if (relocation!=null && !WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.accessibleNavigation) {
      relocationTimeout=Timer(const Duration(seconds:8),() {
        if (mounted) setState(()=>relocation=null);
      });
    }
    listener=AppLifecycleListener(onInactive:_dismiss,onHide:_dismiss);
    final service=widget.s.alerts;
    if (service is ForegroundNotices) {
      subscription=(service as ForegroundNotices).notices.listen(_show);
    }
    if (service is AlertScopeEvents) {
      final policy=service as AlertScopeEvents;
      selection=policy.changes.listen((_) {
        if (room!=null && !policy.selected.contains(room!.id)) _dismiss();
      });
    }
  }

  void _dismiss() {
    timeout?.cancel();
    if (mounted && room!=null) setState(()=>room=null);
  }

  void _show(Room event) {
    if (!mounted || ModalRoute.of(context)?.isCurrent!=true ||
        WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed ||
        widget.s.televisionLayout || event.status!=Broadcast.live) return;
    timeout?.cancel();
    setState(()=>room=event);
    if (!MediaQuery.accessibleNavigationOf(context)) {
      timeout=Timer(const Duration(seconds:7),_dismiss);
    }
  }

  @override
  void dispose() {
    listener.dispose();
    timeout?.cancel();
    relocationTimeout?.cancel();
    unawaited(subscription?.cancel());
    unawaited(selection?.cancel());
    super.dispose();
  }

  Widget _strip(Room event) {
    final palette=Theme.of(context).colorScheme;
    final platform=_siteTitle(widget.s,event.id.source);
    void enter() {
      _dismiss();
      widget.enter(event.id.key);
    }
    final compact=MediaQuery.sizeOf(context).width<360 || MediaQuery.textScalerOf(context).scale(14)>21;
    return Material(color:palette.secondaryContainer,child:SafeArea(bottom:false,child:Semantics(
      liveRegion:true,container:true,child:Padding(padding:const EdgeInsetsDirectional.only(start:14,end:4),
      child:Row(children:[
        Expanded(child:InkWell(onTap:enter,child:Padding(padding:const EdgeInsets.symmetric(vertical:8),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
            AstraText('{name} 开播了',args:{'name':event.name},maxLines:1,overflow:TextOverflow.ellipsis,
                style:TextStyle(color:palette.onSecondaryContainer,fontWeight:FontWeight.w600)),
            Text([platform,if(event.title.isNotEmpty) event.title].join(' · '),
                maxLines:1,overflow:TextOverflow.ellipsis,
                style:TextStyle(fontSize:12,color:palette.onSecondaryContainer)),
          ])))),
        if (compact) IconButton(onPressed:enter,tooltip:'进入房间',icon:const Icon(AstraIcons.play))
        else TextButton(onPressed:enter,child:AstraText('进入房间',style:TextStyle(color:palette.onSecondaryContainer))),
        IconButton(tooltip:'关闭',onPressed:_dismiss,icon:const Icon(Icons.close_rounded)),
      ])))));
  }

  @override
  Widget build(BuildContext context) {
    final event=room;
    final media=MediaQuery.of(context);
    final visible=event!=null && ModalRoute.of(context)?.isCurrent==true &&
        media.viewInsets.bottom==0 && media.size.height-media.padding.vertical>220+media.textScaler.scale(36) &&
        widget.s.library.preference('liveAlertEnabled')==true && widget.s.library.follows(event.id);
    final moved=!visible && relocation!=null && media.size.height>300;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if (visible) _strip(event),
      if (moved) Material(color:Theme.of(context).colorScheme.surfaceContainerHigh,
        child:SafeArea(bottom:false,child:Semantics(liveRegion:true,child:Row(children:[
          const SizedBox(width:16),const Icon(Icons.desktop_windows_outlined,size:20),
          const SizedBox(width:10),
          Expanded(child:Text(relocation!,maxLines:2,overflow:TextOverflow.ellipsis)),
          IconButton(onPressed:()=>setState(()=>relocation=null),tooltip:'关闭',icon:const Icon(Icons.close)),
        ])))),
      Expanded(key:const ValueKey('notice-body'),child:MediaQuery.removePadding(
          context:context,removeTop:visible || moved,child:widget.child)),
    ]);
  }
}
