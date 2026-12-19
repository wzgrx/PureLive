part of '../astra_presentation.dart';

String _roomSource(Services services,Room room) {
  final platform=room.id.source;
  if (platform=='replay') {
    final site=room.id.value.split(':').first;
    return videoSites[site]??(site=='episode'?'哔哩哔哩':'视频与回放');
  }
  return switch(platform) {
    'iptv'=>'网络电视','file'=>'本地文件','direct'=>'直链',
    _=>services.catalog.all.where((s)=>s.id==platform).firstOrNull?.title??platform,
  };
}

void _roomBreakdown(BuildContext context,Services services,String title,Iterable<Room> shown,
    {Iterable<Room>? all,Iterable<Room>? page,String unit='间',
     String allLabel='已加载',String? label,String hint=''}) {
  final cache=<String,String>{};
  AstraCountScope section(String title,Iterable<Room> items)=>AstraCountScope(title,items.map((r){
    final id=r.id.source;
    final source=id=='replay'?_roomSource(services,r):
        cache.putIfAbsent(id,()=>_roomSource(services,r));
    final kind=id=='replay' || r.timeshift!=null?'回放':id=='iptv'?(r.group.isEmpty?'未分组':r.group):
        switch(r.status) {
          Broadcast.live=>'直播',Broadcast.replay=>'回放',
          Broadcast.offline=>'未开播',Broadcast.unknown=>'状态未知',
        };
    return (platform:source,group:kind);
  }),unit:unit,hint:hint);
  showAstraCounts(context,title,[
    if (page!=null) section('当前页',page),
    section(label??(all==null?'已加载':'筛选结果'),shown),
    if (all!=null) section(allLabel,all),
  ]);
}
