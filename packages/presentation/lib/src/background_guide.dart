part of '../astra_presentation.dart';

class _BackgroundCheck extends StatefulWidget {
  const _BackgroundCheck(this.access,this.store);
  final BackgroundAccess access;
  final Library store;
  @override State<_BackgroundCheck> createState()=>_BackgroundCheckState();
}

class _BackgroundCheckState extends State<_BackgroundCheck> {
  late final AppLifecycleListener lifecycle;
  Json? status;
  int revision=0;
  bool waiting=true;
  String? opening;
  @override
  void initState() {
    super.initState();
    lifecycle=AppLifecycleListener(onResume:_read);
    unawaited(_read());
  }

  @override
  void dispose() {
    revision++;
    lifecycle.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    final token=++revision;
    if(!waiting) setState(()=>waiting=true);
    Json? fresh;
    try { fresh=await widget.access.backgroundStatus().timeout(const Duration(seconds:5)); }
    catch (_) { fresh=null; }
    if(mounted && token==revision) setState(() { status=fresh; waiting=false; });
  }

  Future<void> _open(String id) async {
    if(opening!=null) return;
    setState(()=>opening=id);
    try {
      if(id=='exempt') {
        final open=await _systemChoice(context,false,'查看电池优化设置？',['取消','前往设置'],
            info:'如果熄屏后播放经常中断，可以在系统列表中检查 PureLive 的电池优化。调整后台限制可能增加耗电。');
        if(!mounted || open!=1) return;
      }
      if(id=='notifications' && status?['notifications']==false) {
        final askable=(status?['sdk'] as int? ?? 0)>=33 && widget.access is LiveAlerts;
        final answer=await _systemChoice(context,false,'播放通知已关闭',
            ['取消',if(askable)'允许通知','系统设置'],
            info:'允许通知后，可从通知栏控制播放。已拒绝过的权限可以在应用设置中重新开启。');
        if(!mounted || answer==null || answer==0) return;
        if(askable && answer==1) {
          await (widget.access as LiveAlerts).permission(request:true);
          if(mounted) await _read();
          if(!mounted || status?['notifications']==true) return;
          final settings=await _systemChoice(context,false,'通知仍未开启',['取消','去设置'],
              info:'请在系统设置中查看 PureLive 的通知权限。');
          if(!mounted || settings!=1) return;
        }
      }
      final route=await widget.access.openBackgroundPage(id);
      if(!mounted) return;
      if(route=='details' && id!='details' && id!='restricted') {
        notice(context,'此设备没有提供对应入口，已打开应用详情');
      } else if(route=='unavailable') {
        notice(context,'请从系统设置进入 PureLive 应用详情');
      }
    } catch (_) {
      if(mounted) notice(context,'未能打开系统设置，请手动核对');
    } finally {
      if(mounted) setState(()=>opening=null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data=status??const <String,Object?>{};
    final api=data['sdk'] is int?data['sdk'] as int:0;
    final vendor=data['vendor'];
    final palette=Theme.of(context).colorScheme;
    bool? flag(String id)=>switch(data[id]) { true=>true,false=>false,_=>null };
    bool? off(String id)=>switch(flag(id)) { true=>false,false=>true,null=>null };
    Widget item(String id,String title,bool? ok,String hint,{String? manual}) {
      final label=ok==true?'正常':ok==false?'需核对':manual??'待核对';
      return ListTile(
        leading:Icon(ok==true?Icons.check_circle_outline:ok==false?Icons.info_outline:Icons.help_outline,
            color:ok==false?palette.error:palette.primary),
        title:Text(title),subtitle:Text(label+' · '+hint),
        trailing:opening==id?const AstraActivity(size:20):const Icon(Icons.chevron_right),
        onTap:opening==null?()=>_open(id):null);
    }
    final enabled=widget.store.preference('enableBackgroundPlay')==true;
    final brand=data['brand']?.toString()??'Android';
    return Scaffold(appBar:AppBar(title:const AstraText('后台播放检查'),actions:[
      IconButton(tooltip:'重新检查',onPressed:waiting?null:_read,icon:const Icon(AstraIcons.refresh)),
    ]),body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:720),
      child:ListView(padding:const EdgeInsets.fromLTRB(12,10,12,30),children:[
        if(waiting) const LinearProgressIndicator(),
        ListTile(title:Text(brand+' · Android '+(data['release']?.toString()??'版本未知')),
          subtitle:Text(enabled?'已开启后台继续播放。返回此页时会重新读取状态。':'请先在「播放与解码」中开启后台继续播放。')),
        if(!waiting && status==null) const ListTile(title:Text('暂时读不到设备状态，请重新检查。')),
        item('notifications','应用通知',flag('notifications'),'在系统中查看通知权限。'),
        if(api>=26) item(data['channel']==null?'notifications':'channel','后台播放通知',
            flag('channel'),data['channel']==null?'首次使用后台播放后可核对独立通知通道。':'控制播放通知的显示。'),
        if(api>=23) item('exempt','电池优化',flag('exempt'),
            flag('exempt')==true?'应用已不受系统电池优化限制。':'若锁屏后播放中断，可在电池优化列表里检查本应用。'),
        if(api>=28) item('restricted','后台运行',off('restricted'),'查看应用详情中的电池和后台运行选项。'),
        if(api>=24) item('data','后台流量',switch(data['data']) { 1||2=>true,3=>false,_=>null },
            switch(data['data']) {1=>'流量节省已关闭。',2=>'已允许后台使用流量。',3=>'流量节省可能影响移动网络播放。',_=>'请检查后台数据权限。'}),
        item('powerSave','系统省电模式',off('powerSave'),'省电模式可能限制长时间后台播放。'),
        if(vendor is String && vendor.isNotEmpty)...[
          const Divider(),
          const ListTile(title:Text('厂商设置'),subtitle:Text('以下选项需要在设备上核对。系统版本不同，名称和位置可能不同。')),
          if(const {'xiaomi','oppo','vivo','huawei','honor'}.contains(vendor))
            item('startup','应用启动管理',null,'查看自启动、关联启动或后台活动设置。',manual:'手动检查'),
          if(const {'xiaomi','oppo','vivo','samsung','meizu'}.contains(vendor))
            item('vendorPower',vendor=='samsung'?'休眠应用':'应用耗电管理',null,
                '核对 PureLive 是否在受限制的应用列表中。',manual:'手动检查'),
          const ListTile(title:Text('最近任务'),subtitle:Text('若系统清理后台任务时停止播放，可核对最近任务中的保留选项。')),
        ],
        item('details','应用详情',null,'查看系统为 PureLive 提供的选项。',manual:'系统设置'),
      ])))));
  }
}

Future<void> _offerBackgroundCheck(BuildContext ctx,Services s) async {
  final access=s.alerts;
  if(access is! BackgroundAccess || s.televisionLayout ||
      s.library.preference('backgroundCheckOffered')==true) return;
  final system=access as BackgroundAccess;
  try {
    final data=await system.backgroundStatus().timeout(const Duration(seconds:4));
    if(!ctx.mounted || ModalRoute.of(ctx)?.isCurrent!=true ||
        s.library.preference('enableBackgroundPlay')!=true ||
        s.library.preference('backgroundCheckOffered')==true) return;
    if((data['vendor']??'')=='' && data['notifications']!=false &&
        data['channel']!=false && data['restricted']!=true && data['data']!=3) return;
    s.library.setPreference('backgroundCheckOffered',true);
    final go=await _systemChoice(ctx,false,'检查后台播放设置？',['以后再说','查看设置'],
        info:'已开启后台播放。系统省电策略和通知设置可能影响锁屏后的播放。你可以随时在播放与解码中重新检查。');
    if(ctx.mounted && go==1) await Navigator.push(ctx,MaterialPageRoute<void>(
        builder:(_)=>_BackgroundCheck(system,s.library)));
  } catch (_) {
    // The manual entry stays available when the host has not attached yet.
  }
}

Future<void> _recordNotifications(BuildContext ctx,Services s) async {
  final request=s.recordingPermission;
  if(request==null) return;
  final choice=await _systemChoice(ctx,s.televisionLayout,'开启录制通知？',['以后再说','继续'],
      info:'通知栏会显示录制数量和运行时长，可进入录制中心或停止录制。系统的录制状态与中断提醒可分别设置。');
  if(!ctx.mounted || choice!=1) return;
  final ok=await request();
  if(!ctx.mounted) return;
  if(ok) { notice(ctx,'录制通知已允许');return; }
  final access=s.alerts;
  if(access is! BackgroundAccess) { notice(ctx,'请检查系统通知设置'); return; }
  final open=await _systemChoice(ctx,s.televisionLayout,'录制通知仍未开启',['取消','去设置'],
      info:'请核对应用的通知权限和「录制状态」通道。');
  if(open==1 && ctx.mounted) {
    try {
      final route=await (access as BackgroundAccess).openBackgroundPage('recordChannel');
      if(ctx.mounted && route=='unavailable') notice(ctx,'请从应用详情检查录制通知');
    } catch (_) { if(ctx.mounted) notice(ctx,'暂时无法打开通知设置'); }
  }
}
