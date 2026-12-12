part of 'astra_providers.dart';

class RedChat implements LiveChat {
  RedChat(this.visitor);
  final PublicLivePages visitor;

  @override
  Stream<ChatEvent> listen(RoomId id) {
    if (id.source != 'xiaohongshu' || !RegExp(r'^[1-9]\d{0,19}$').hasMatch(id.value)) {
      throw const Failure(Problem.malformed,'无效的小红书场次');
    }
    bool ready = false;
    return visitor.messages(id.value).expand<ChatEvent>((frame) sync* {
      if (frame['room'] != id.value || frame['kind'] != 'chat') return;
      if (!ready) {
        ready = true;
        yield const ChatEvent(ChatKind.connected,'已连接');
      }
      for (final event in _rows(frame['events']).take(256)) {
        final author = _str(event['author']), label = _str(event['badge']);
        if (author.length > 512 || label.length > 128) continue;
        final level = _number(event['level']);
        final key = _str(event['id']);
        final message = key.isEmpty || key.length > 160 ? '' : 'xhs:$key';
        switch (event['type']) {
          case 'text':
            final text = _str(event['text']);
            if (text.isEmpty || text.length > 8192) continue;
            yield ChatEvent(ChatKind.text,text,author:author,senderId:_str(event['sender']),badge:label,fansLevel:level > 0 ? level : null,id:message);
          case 'gift_comment' || 'gift_dock_and_effect':
            final name = _str(event['name']);
            if (name.isEmpty || name.length > 512) continue;
            final price = int.tryParse(_str(event['price']));
            final count = max(1,_number(event['count']));
            if (count > 1000000) continue;
            yield ChatEvent(ChatKind.gift,'送出 $name × $count',author:author,senderId:_str(event['sender']),badge:label,fansLevel:level > 0 ? level : null,id:message,
              gift:GiftDetail(count:count,currency:'平台币',
                unitPrice:price != null && price >= 0 && price <= 1000000000 ? price : null));
          default:
            final action = switch (event['type']) {
              'audience_join_v2' => '进入直播间', 'praise' => '为主播点赞了',
              'follow_emcee' => '关注了主播', 'join_fans_group' => '加入了粉丝团',
              'light' => '正在观看', _ => '',
            };
            if (action.isNotEmpty && author.isNotEmpty) {
              yield ChatEvent(ChatKind.system,action,author:author,id:message);
            }
        }
      }
    });
  }
}
