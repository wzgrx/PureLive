part of 'astra_providers.dart';

/// A page can include the viewer profile, several cards and a nextRoomInfo
/// recommendation. Only roomData can establish the identity we are opening.
final class _RedBroadcast {
  const _RedBroadcast(this.info,this.host,this.presenter,this.ended);
  final Json info,host;
  final String presenter;
  final bool ended;

  static _RedBroadcast? read(String page,String requested) {
    final markers=RegExp(r'(?:^|<script\b[^<>]*>)\s*window\.__INITIAL_STATE__\s*=\s*')
        .allMatches(page).take(2).toList(growable:false);
    if (markers.isEmpty) throw const Failure(Problem.unavailable,'小红书未返回直播间资料');
    // Two page states are ambiguous even if the first one looks playable.
    // Do not let a stale first script establish a persistent follow.
    if (markers.length!=1 || !page.startsWith('{',markers.single.end)) {
      throw const Failure(Problem.malformed,'小红书未返回直播间资料');
    }
    final state=_map(_map(_jsonAt(page,markers.single.end))['liveStream']);
    final payload=_map(state['roomData']);
    final info=_map(payload['roomInfo']),host=_map(payload['hostInfo']);
    // Only an explicit missing-room answer is a successful empty search.
    // Never turn a changed page or a server error into an offline streamer.
    if (state['pageStatus']=='error' && info.isEmpty &&
        const {'未找到直播间，请稍后再试','未找到直播间'}.contains(_str(state['errorMessage']))) {
      return null;
    }
    if (state['pageStatus']!='success' || info.isEmpty) {
      throw const Failure(Problem.unavailable,'该分享链接已过期或房间号发生变化');
    }
    final title=info['roomTitle'];
    if (payload['hostInfo'] is! Json || title!=null && (title is! String || title.length>4096)) {
      throw const Failure(Problem.malformed,'小红书未返回直播间资料');
    }
    final status=_number(info['status']);
    final ended=status==3 && state['liveStatus']=='end';
    final live=status==2 && state['liveStatus']=='success';
    if (!live && !ended) throw const Failure(Problem.unavailable,'平台未确认当前直播状态');

    // The ended S01 page has no roomInfo.roomId. A recommended room ID on
    // the same page must neither disprove the end nor replace the old host.
    final number=info['roomId']??info['room_id'];
    if (number==null && ended) return _RedBroadcast(info,host,'',true);
    if (_str(number)!=requested) {
      throw const Failure(Problem.unavailable,'该分享链接已过期或房间号发生变化');
    }
    final owners=<String>{};
    void accept(Object? raw) {
      final uid=Xiaohongshu._hostId([raw]);
      if (uid.isNotEmpty) owners.add(uid);
    }
    for (final raw in [host['userId'],host['user_id'],host['id'],info['hostId'],info['host_id']]) {
      accept(raw);
    }
    // Original S01 uses a lowercase "deeplink" inside roomInfo. Read the
    // public page only. A pasted share can never supply a presenter ID.
    for (final data in [info,payload,state]) {
      for (final key in const ['deeplink','deepLink','jumpUrl']) {
        final raw=data[key];
        if (raw is! String || raw.length>8192) continue;
        final uri=Uri.tryParse(raw);
        if (uri==null || uri.hasFragment) continue;
        final room=RedLiveLink.appNumber(uri)??RedLiveLink.webNumber(uri);
        if (room!=requested) continue;
        try {
          final fields=uri.queryParametersAll;
          final ids=[...?fields['room_id'],...?fields['roomId']];
          if (ids.isNotEmpty && (ids.length!=1 || ids.single!=requested)) continue;
          final hosts=[...?fields['host_id'],...?fields['hostId']];
          if (hosts.length==1) {
            accept(hosts.single);
          } else if (hosts.length>1) {
            throw const Failure(Problem.malformed,'场次返回的主播资料有冲突');
          }
        } on FormatException {
          continue;
        }
      }
    }
    if (owners.length>1) throw const Failure(Problem.malformed,'场次返回的主播资料有冲突');
    return _RedBroadcast(info,host,owners.firstOrNull??'',ended);
  }
}

/// Shared by one wave of follow refreshes. Requests for different hosts may
/// stop on different pages. Only the next missing cursor can start a request.
final class _RedSquarePages {
  _RedSquarePages(this._read);
  final Future<_RoomChunk<String>> Function(String cursor) _read;
  final _age=Stopwatch()..start();
  final _visited=<String>{};
  final _pages=<List<Room>>[];
  String? _next='0';
  Future<void>? _pending;

  bool get expired=>_age.elapsed>=const Duration(seconds:30);

  Future<void> _append(String cursor) async {
    final page=await _read(cursor).timeout(const Duration(seconds:9));
    _visited.add(cursor);
    _pages.add(page.rooms);
    _next=_visited.contains(page.next)?null:page.next;
  }

  Future<List<Room>> find(bool Function(Room) accepts) async {
    final elapsed=Stopwatch()..start();
    for (var index=0;index<5;index++) {
      if (index==_pages.length) {
        final cursor=_next;
        if (cursor==null) break;
        final left=const Duration(seconds:3)-elapsed.elapsed;
        if (left<=Duration.zero) throw TimeoutException('小红书直播列表读取超时');
        final inFlight=_pending??=_append(cursor).whenComplete(()=>_pending=null);
        await inFlight.timeout(left);
      }
      final found=<RoomId,Room>{};
      for (final item in _pages[index]) {
        if (accepts(item)) found[item.id]=item;
        if (found.length>1) break;
      }
      if (found.isNotEmpty) return found.values.toList(growable:false);
    }
    return const [];
  }
}
