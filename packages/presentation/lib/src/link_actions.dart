part of '../astra_presentation.dart';

/// Text is local until the viewer selects a destination. Do not confuse
/// a platform's own path (even one ending in .json) with an IPTV resource.
LinkResource? _resourceKind(String value,Room? room) {
  final uri=Uri.tryParse(value);
  final kind=SharedText.resource(uri,room:room!=null && room.id.source!='direct');
  if (room!=null && kind!=LinkResource.playlist) return null;
  return kind;
}

String _resourceTitle(BuildContext context,LinkResource kind)=>ClientWords.of(context,switch(kind) {
  LinkResource.playlist=>'播放列表',
  LinkResource.schedule=>'节目单',
  LinkResource.web=>'分享链接',
  LinkResource.retired=>'该平台已停止支持',
});

enum _LinkChoice { play, playlist, schedule, browser, keyword, cancel }

/// Return a room only for actual playback. Cancel, imports, browser launches
/// and failed resource actions never fall back to an ordinary keyword search.
Future<Room?> _openResource(BuildContext context,Services s,String value,LinkResource kind,
    bool Function() current,{ValueChanged<String>? search,VoidCallback? delivered}) async {
  if (!context.mounted || !current()) return null;
  if (kind==LinkResource.retired) throw const Failure(Problem.unsupported,'该平台已停止支持');
  final uri=Uri.tryParse(value);
  if (uri==null || SharedText.resource(uri)!=kind) {
    throw const Failure(Problem.malformed,'直播链接无效');
  }
  final web=kind==LinkResource.web;
  final handler=s.handleLink;
  final options=<_LinkChoice>[
    if ((web || uri.path.toLowerCase().endsWith('.m3u8')) && s.mediaForUri!=null) _LinkChoice.play,
    if (handler!=null && kind!=LinkResource.schedule) _LinkChoice.playlist,
    if (handler!=null && kind!=LinkResource.playlist) _LinkChoice.schedule,
    if (web && handler!=null) _LinkChoice.browser,
    // Never forward a signed or parameterized location to unrelated sites.
    if (web && search!=null && !uri.hasQuery && !uri.hasFragment && value.length<=200)
      _LinkChoice.keyword,
    _LinkChoice.cancel,
  ];
  if (options.length==1) throw const Failure(Problem.unsupported,'此来源暂不支持该操作，已保留原有记录');
  String label(_LinkChoice action)=>ClientWords.of(context,switch(action) {
    _LinkChoice.play=>'播放',
    _LinkChoice.playlist=>'导入播放列表',
    _LinkChoice.schedule=>'导入节目单',
    _LinkChoice.browser=>'在网页打开',
    _LinkChoice.keyword=>'作为关键词搜索',
    _LinkChoice.cancel=>'取消',
  });
  final selected=await _systemChoice(context,s.televisionLayout,_resourceTitle(context,kind),
      options.map(label).toList(),info:uri.authority);
  if (!context.mounted || !current() || selected==null) return null;
  final action=options[selected];
  if (action==_LinkChoice.cancel) return null;
  if (action==_LinkChoice.play) return s.mediaForUri!(uri);
  if (action==_LinkChoice.keyword) {
    search!(value);
    return null;
  }
  if (handler==null) return null;
  final operation=switch(action) {
    _LinkChoice.playlist=>LinkOperation.playlist,
    _LinkChoice.schedule=>LinkOperation.schedule,
    _=>LinkOperation.browser,
  };
  var name='';
  if (operation!=LinkOperation.browser) {
    final leaf=uri.pathSegments.lastOrNull??'';
    final hint=operation==LinkOperation.playlist &&
        RegExp(r'^[^\\/?#\x00-\x1f]{1,114}\.(m3u8?|txt)$',caseSensitive:false).hasMatch(leaf)
        ?SharedDocument.suggestedName(leaf):uri.host;
    final title=operation==LinkOperation.playlist?'播放列表名称':'节目源名称';
    final text=await _TvEditor.of(s).askFor(context,s,ClientWords.of(context,title),
        ClientWords.of(context,'输入名称'),initial:hint,limit:120);
    if (!context.mounted || !current() || text==null) return null;
    name=text.trim();
    if (name.isEmpty || name.length>120 || name.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
      throw const Failure(Problem.malformed,'名称需在 1 至 120 字内');
    }
  }
  final ok=await handler(context,uri,operation,name,current);
  if (ok) delivered?.call();
  if (!context.mounted || !current()) return null;
  if (operation==LinkOperation.browser) {
    if (!ok) throw const Failure(Problem.unavailable,'未能打开网页');
  } else if (ok) {
    notice(context,ClientWords.of(context,operation==LinkOperation.playlist?'已导入播放列表':'已导入节目单'));
  }
  return null;
}
