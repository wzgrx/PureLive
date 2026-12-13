part of 'astra_providers.dart';

/// Only the public text shown in this room is eligible. No account, network
/// credentials or arbitrary script results cross the visitor boundary.
class PageComments implements LiveChat {
  PageComments(this.site,this.reader);
  final _DirectorySite site;
  final PublicLivePages reader;
  @override
  Stream<ChatEvent> listen(RoomId id) async* {
    final guest = reader;
    if (guest is! LiveTextPages) throw const Failure(Problem.unsupported,'本机缺少独立访客环境');
    if (id.source != site.id || !site.valid(id.value)) throw const Failure(Problem.malformed,'直播链接无效');
    final platform = site;
    if (platform is JdLive) {
      final (room,detail) = await platform._inspect(platform.stub(id.value));
      if (room.status != Broadcast.live || _number(detail['secret']) == 1) {
        throw const Failure(Problem.unsupported,'回放和专属直播没有公开聊天');
      }
    }
    bool ready = false;
    await for (final page in guest.comments(id)) {
      if (page['site'] != id.source || page['room'] != id.value) continue;
      if (page['kind'] == 'waiting' && !ready) {
        yield const ChatEvent(ChatKind.waiting,'公开聊天区已加载，等待第一条弹幕');
        continue;
      }
      if (page['kind'] != 'chat') continue;
      for (final item in _rows(page['events']).take(64)) {
        final name = _str(item['author']),body = _str(item['text']);
        if (name.isEmpty || body.isEmpty || name.length > 160 || body.length > 2048) continue;
        if (!ready) {
          ready = true;
          yield const ChatEvent(ChatKind.connected,'已连接');
        }
        final key = _str(item['id']);
        yield ChatEvent(ChatKind.text,body,author:name,id:key.length > 150 ? '' : key);
      }
    }
  }
}
