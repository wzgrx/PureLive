part of '../astra_presentation.dart';

/// Clipboard detection should not prompt users to open their own shares.
final _writtenShares=<String>{};
Future<void> _copyPublicRoom(BuildContext context,String text) async {
  try {
    await Clipboard.setData(ClipboardData(text:text));
    _writtenShares.remove(text);
    _writtenShares.add(text);
    if(_writtenShares.length>64) _writtenShares.remove(_writtenShares.first);
    if(context.mounted) notice(context,'已复制');
  } catch (_) {
    if(context.mounted) notice(context,'复制失败，请检查剪贴板权限');
  }
}

Future<bool> _confirmCode(BuildContext context,Services s,Room room) async {
  final choice=await _systemChoice(context,s.televisionLayout,ClientWords.of(context,'打开分享码中的直播间？'),
      [ClientWords.of(context,'取消'),ClientWords.of(context,'打开')],
      info:_profileLabel(s,room)+'\n'+ClientWords.of(context,'将从对应平台获取直播间的当前信息。'));
  return context.mounted && choice==1;
}

Future<void> _shareCard(BuildContext context,Services s,Room room) async {
  final code=RoomShare.encode(room);
  final link=room.shareId.sharePage?.toString();
  if(code.isEmpty && link==null) return;
  final tv=s.televisionLayout;
  final portable=link??code;
  final system=const {'android','ios'}.contains(s.operatingSystem) && !tv;

  Future<void> send(BuildContext ctx) async {
    final render=ctx.findRenderObject();
    final box=render is RenderBox && render.hasSize?render:null;
    final point=box?.localToGlobal(Offset.zero);
    try {
      final shown=await const MethodChannel('astra/host').invokeMethod<bool>('sharePublicRoom',{
        'text':portable,
        if(point!=null && box!=null) ...{
          'x':point.dx,'y':point.dy,'width':box.size.width,'height':box.size.height,
        },
      });
      if(shown==true) return;
    } on PlatformException { /* Copy remains available. */ }
    on MissingPluginException { /* Some desktop hosts have no share sheet. */ }
    if(ctx.mounted) notice(ctx,'当前设备没有可用的分享面板，请使用复制选项');
  }

  await showDialog<void>(context:context,builder:(ctx) {
    final ink=tv?_tvInk:Theme.of(ctx).colorScheme.onSurface;
    final qr=s.qr;
    return Dialog(backgroundColor:tv?_tvPanel:null,child:ConstrainedBox(
      constraints:const BoxConstraints(maxWidth:520),
      child:SingleChildScrollView(padding:const EdgeInsets.all(16),child:Column(
        mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Row(children:[
            _ProfileMark(s,room),const SizedBox(width:10),
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(room.name,maxLines:1,overflow:TextOverflow.ellipsis,
                style:TextStyle(color:ink,fontSize:18,fontWeight:FontWeight.bold)),
              Text(_profileLabel(s,room),style:TextStyle(color:ink),maxLines:1,overflow:TextOverflow.ellipsis),
            ])),
            IconButton(tooltip:'关闭',color:ink,onPressed:()=>Navigator.pop(ctx),icon:const Icon(Icons.close)),
          ]),
          if(qr!=null) ...[
            const SizedBox(height:12),
            Center(child:Semantics(label:'直播间二维码',child:ConstrainedBox(
              constraints:const BoxConstraints(maxWidth:232),child:AspectRatio(aspectRatio:1,child:qr(portable))))),
            Text(link==null?'使用 PureLive 扫描，或复制分享码到搜索栏':'扫码查看平台直播间',
              textAlign:TextAlign.center,style:TextStyle(color:ink)),
          ],
          const SizedBox(height:10),
          if(system) Builder(builder:(button)=>_systemLine(false,'系统分享',()=>send(button),icon:Icons.share_outlined)),
          if(link!=null) _systemLine(tv,'复制直播间网址',()=>_copyPublicRoom(ctx,link),
              icon:Icons.link,first:true),
          if(code.isNotEmpty) _systemLine(tv,'复制 PureLive 分享码',()=>_copyPublicRoom(ctx,code),
              icon:Icons.copy,first:link==null),
        ]))));
  });
}
