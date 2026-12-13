part of '../astra_presentation.dart';

class _AlertsPage extends StatefulWidget {
  const _AlertsPage(this.s);
  final Services s;
  @override
  State<_AlertsPage> createState()=>_AlertsPageState();
}

class _AlertsPageState extends State<_AlertsPage> {
  Library get store=>widget.s.library;
  LiveAlerts get delivery=>widget.s.alerts!;
  bool busy=false, granted=false;
  String? error;
  late final AppLifecycleListener lifecycle;
  @override
  void initState() {
    super.initState();
    lifecycle=AppLifecycleListener(onResume:()=>_permission());
    unawaited(_permission());
  }
  Future<void> _permission() async {
    final value=await delivery.permission();
    if (mounted) setState(()=>granted=value);
  }
  @override
  void dispose() { lifecycle.dispose(); super.dispose(); }

  Future<void> _write(String key,Object value) async {
    if(busy) return;
    setState(() { busy=true; error=null; });
    try {
      if(key=='liveAlertEnabled' && value==true) {
        granted=await delivery.permission(request:true);
        if (!mounted) return;
        if(!granted) {error='通知权限未开启，可在系统应用设置中允许开播提醒'; return;}
      }
      store.setPreference(key,value);
      await delivery.sync();
    } catch(e) {
      error=e is Failure ? e.description:'提醒设置保存失败';
    } finally { if(mounted) setState(()=>busy=false); }
  }

  Future<void> _choose({required bool groups}) async {
    final key=groups?'liveAlertTagIds':'liveAlertRoomKeys';
    final candidates=store.favorites.where(alertEligible);
    final model=store;
    final known=groups && model is FollowNotes?(model as FollowNotes).loadFollowNotes().labels:null;
    Iterable<String> roomTags(Room room)=>known==null?store.tagsFor(room.id):known[room.id.key]??const [];
    final entries=groups
        ? {for(final room in candidates) for(final tag in roomTags(room)) tag:tag}
        : {for(final room in candidates) room.id.key:room.name};
    final keys=entries.keys.toList();
    final chosen=alertNames(store,key).intersection(keys.toSet());
    if(entries.isEmpty) {
      notice(context,groups?'请先为关注的主播添加标签':'还没有可提醒的直播间');
      return;
    }
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(
      builder:(ctx,change)=>AlertDialog(
        title:Text(groups?'选择提醒标签':'选择提醒房间'),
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
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text('保存（'+chosen.length.toString()+'）')),
        ],
      )));
    if (mounted && ok==true) await _write(key,chosen.toList());
  }

  @override
  Widget build(BuildContext context) {
    final enabled=store.preference('liveAlertEnabled')==true;
    final selection=alertSelection(store);
    return Scaffold(appBar:AppBar(title:const AstraText('开播提醒')),body:SafeArea(child:ListView(children:[
      if (busy) const LinearProgressIndicator(),
      SwitchListTile(autofocus:true,title:const Text('关注主播开播时通知我'),
        subtitle:Text(granted?'自动刷新时检查，首次只记录状态':'需允许系统通知'),
        value:enabled,onChanged:busy?null:(v)=>_write('liveAlertEnabled',v)),
      if(enabled && !granted)
        ListTile(leading:const Icon(Icons.notifications_off_outlined),title:const Text('请求通知权限'),
          onTap:busy?null:()=>_write('liveAlertEnabled',true)),
      if(error!=null) Padding(padding:const EdgeInsets.all(16),
          child:Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
      SwitchListTile(title:const Text('后台检查'),value:store.preference('liveAlertBackground')!=false,
        subtitle:const Text('由 Android 安排，间隔至少 15 分钟。每次轮换检查最多 20 个房间，只读取公开状态，可能延迟。'),
        onChanged:!enabled || busy?null:(v)=>_write('liveAlertBackground',v)),
      const Divider(),
      ListTile(title:Text('共 '+selection.length.toString()+' 个房间'),
        subtitle:const Text('提醒所选标签与单独选择的房间。两项都留空时覆盖全部支持的关注。')),
      for (final entry in const [('liveAlertTagIds','按标签选择'),('liveAlertRoomKeys','单独选择房间')])
        ListTile(title:Text(entry.$2),subtitle:Text('已选择 '+alertNames(store,entry.$1).length.toString()+' 项'),
          trailing:const Icon(Icons.chevron_right),onTap:busy?null:()=>_choose(groups:entry.$1=='liveAlertTagIds')),
    ])));
  }
}
