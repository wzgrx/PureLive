part of 'astra_providers.dart';

/// Read live chat with the web client version and cursor returned for this
/// exact watch page. A replay or a page without live chat has no subscription.
class YouTubeMessages implements LiveChat {
  YouTubeMessages(this.site,{this.all});
  final bool Function()? all;
  final YouTubeLive site;

  Json? _renderer(Object? node,[int depth = 0]) {
    if (depth > 40) return null;
    if (node is Json && node['liveChatRenderer'] is Json) return _map(node['liveChatRenderer']);
    final Iterable children = node is Map ? node.values : node is List ? node : const [];
    for (final child in children) {
      final found = _renderer(child,depth+1);
      if (found != null) return found;
    }
    return null;
  }

  (String,int)? _next(Json raw) {
    for (final item in _rows(raw['continuations'])) {
      for (final mode in item.values) {
        final entry = _map(mode);
        final key = _str(entry['continuation']);
        if (key.isEmpty || key.length > 32768) continue;
        return (key,(_number(entry['timeoutMs']) > 0 ? _number(entry['timeoutMs']) : 2000).clamp(1000,5000));
      }
    }
    return null;
  }

  static const _pictures = ['ytimg.com','googleusercontent.com','ggpht.com','youtube.com'];

  static (String,List<ChatEmote>) _content(Object? node) {
    final message = _map(node);
    if (message['runs'] is! List) return (_str(message['simpleText'] ?? message['content']),const <ChatEmote>[]);
    final buf = StringBuffer();
    final marks = <ChatEmote>[];
    for (final item in _rows(message['runs']).take(256)) {
      if (item['text'] is String) {
        buf.write(item['text']);
      } else if (item['emoji'] is Json) {
        final symbol = _map(item['emoji']);
        final code = _str(symbol['emojiId']);
        final shortcuts = symbol['shortcuts'];
        final label = shortcuts is List ? _str(shortcuts.firstOrNull) : '';
        final isCustom = symbol['isCustomEmoji'] == true;
        final begin = buf.length;
        buf.write(isCustom && label.isNotEmpty ? label : code);
        if (!isCustom || buf.length == begin || marks.length >= 24) continue;
        final url = _rows(_map(symbol['image'])['thumbnails']).lastOrNull?['url'];
        final picture = _chatImage(url,_pictures);
        if (picture != null) marks.add(ChatEmote(begin,buf.length,picture));
      }
    }
    return (buf.toString(),marks);
  }

  ChatEvent? _item(Json item,Map<String,int> durations) {
    for (final part in item.entries) {
      final type = part.key;
      final row = _map(part.value);
      final id = _str(row['id']);
      final user = _content(row['authorName']).$1;
      final uid = _str(row['authorExternalChannelId']);
      final (text,marks) = _content(row['message']);
      switch (type) {
        case 'liveChatTextMessageRenderer':
          if (text.trim().isEmpty || text.length > 8192) return null;
          return ChatEvent(ChatKind.text,text,id:id,author:user,senderId:uid,emotes:marks);
        case 'liveChatPaidMessageRenderer' || 'liveChatPaidStickerRenderer':
          final amount = _content(row['purchaseAmountText']).$1;
          final sticker = _map(row['sticker']);
          final description = _str(_map(_map(sticker['accessibility'])['accessibilityData'])['label']);
          final body = text.isNotEmpty ? text : _firstLabel([description,if (sticker.isNotEmpty) '超级贴纸']);
          if (body.isEmpty && amount.isEmpty) return null;
          final shown = [if (amount.isNotEmpty) amount, if (body.isNotEmpty) body].join(' · ');
          final shift = shown.length-body.length;
          final micros = _number(row['timestampUsec']);
          final start = micros > 0 && micros < 8000000000000000 ?
              DateTime.fromMicrosecondsSinceEpoch(micros) : DateTime.now();
          final image = _chatImage(_rows(sticker['thumbnails']).lastOrNull?['url'],_pictures);
          return ChatEvent(ChatKind.highlight,shown,id:id,author:user,senderId:uid,
            expiresAt:start.add(Duration(seconds:durations[id] ?? 60)),
            emotes:[
              if (image != null && body.isNotEmpty && text.isEmpty) ChatEmote(shift,shown.length,image),
              for (final e in marks) ChatEmote(shift+e.start,shift+e.end,e.url),
            ]);
        case 'giftMessageViewModel':
          final body = _content(row['text']).$1;
          if (body.isEmpty) return null;
          final image = _chatImage(_rows(_map(row['giftImage'])['sources']).lastOrNull?['url'],_pictures);
          return ChatEvent(ChatKind.gift,body,id:id,senderId:uid,author:user,
            gift:GiftDetail(count:1,icon:image));
        case 'liveChatMembershipItemRenderer' ||
              'liveChatSponsorshipsGiftPurchaseAnnouncementRenderer' ||
              'liveChatSponsorshipsGiftRedemptionAnnouncementRenderer':
          final header = _map(_map(row['header'])['liveChatSponsorshipsHeaderRenderer']);
          final label = _firstLabel([_content(header['primaryText']).$1,_content(row['headerSubtext']).$1,
            _content(row['headerPrimaryText']).$1,_content(row['primaryText']).$1]);
          final body = [if (label.isNotEmpty) label, if (text.isNotEmpty) text].join(' · ');
          if (body.isEmpty) return null;
          return ChatEvent(ChatKind.system,body,id:id,senderId:uid,membership:true,
            author:_firstLabel([user,_content(header['authorName']).$1]));
      }
    }
    return null;
  }

  Iterable<ChatEvent> _actions(Json data) sync* {
    final actions = _rows(data['actions']).take(1536);
    final durations = <String,int>{};
    for (final action in actions) {
      if (action['addLiveChatTickerItemAction'] == null) continue;
      final card = _map(_map(action['addLiveChatTickerItemAction'])['item']);
      for (final raw in card.values.whereType<Json>()) {
        final id = _str(raw['id']);
        final seconds = _number(raw['fullDurationSec']);
        if (id.isNotEmpty && seconds > 0) durations[id] = min(seconds,86400);
      }
    }
    for (final action in actions) {
      final message = _map(action['removeChatItemAction'] ?? action['markChatItemAsDeletedAction']);
      final author = _map(action['removeChatItemByAuthorAction'] ?? action['markChatItemsByAuthorAsDeletedAction']);
      final key = _str(message['targetItemId']), uid = _str(author['externalChannelId']);
      if (key.isNotEmpty || uid.isNotEmpty) {
        yield ChatEvent(ChatKind.deletion,'',id:key,senderId:uid);
      } else {
        final item = _item(_map(_map(action['addChatItemAction'])['item']),durations);
        if (item != null) yield item;
      }
    }
  }

  @override
  Stream<ChatEvent> listen(RoomId id) {
    final web = site.http;
    if (web is! JsonPoster) throw const Failure(Problem.unsupported,'缺少 JSON 请求支持');
    final post = web as JsonPoster;
    final showAll = all?.call() == true;
    String cursor = '';
    late String video,version;
    bool joined = false;
    Future<Json> fetch(String action,Json args) async {
      final body = await post.postJson(Uri.https(site.home,'/youtubei/v1/' + action,{'prettyPrint':'false'}),{
        'context':{'client':{'clientName':'WEB','clientVersion':version,'hl':'zh-CN'}},
        ...args,
      },headers:{...site.headers,'Origin':'https://www.youtube.com','X-YouTube-Client-Name':'1',
        'X-YouTube-Client-Version':version,'Referer':'https://www.youtube.com/watch?v=' + video});
      return _map(_looseJson(body));
    }
    return _pollMessages((emit,closed) async {
      if (cursor.isEmpty) {
        final (data,html) = await site.watchPage(id.value);
        if (closed()) return Duration.zero;
        video = _str(_map(data['videoDetails'])['videoId']);
        version = RegExp(r'"(?:INNERTUBE_CLIENT_VERSION|INNERTUBE_CONTEXT_CLIENT_VERSION)"\s*:\s*"([0-9.]{4,48})"')
            .firstMatch(html)?[1] ?? '';
        if (!YouTubeLive._video.hasMatch(video) || version.isEmpty) {
          throw const Failure(Problem.unavailable,'直播页缺少公开聊天参数');
        }
        final start = RegExp(r'\bytInitialData\s*=\s*\{').firstMatch(html);
        Json? live = start == null ? null : _renderer(_jsonAt(html,start.end-1));
        live ??= _renderer(await fetch('next',{'videoId':video}));
        if (closed()) return Duration.zero;
        if (live == null || live['isReplay'] == true) throw const Failure(Problem.unavailable,'没有实时聊天');
        // Honor the explicit live-chat menu cursor when the page provides it.
        final menu = _map(_map(_map(live['header'])['liveChatHeaderRenderer'])['viewSelector']);
        final choices = _rows(_map(menu['sortFilterSubMenuRenderer'])['subMenuItems']);
        final mode = choices.where((c) {
          if (!showAll) return c['selected'] == true;
          final title = _str(c['title']).trim().toLowerCase();
          return c['id'] == 'LIVE_CHAT' ||
              const {'live chat','实时聊天','实时聊天消息','即時通訊','すべてのチャット'}.contains(title);
        }).firstOrNull;
        final preferred = _str(_map(_map(mode?['continuation'])['reloadContinuationData'])['continuation']);
        cursor = preferred.isNotEmpty && preferred.length <= 32768 ? preferred : _next(live)?.$1 ?? '';
        if (cursor.isEmpty || cursor.length > 32768) throw const Failure(Problem.unavailable,'频道未提供聊天数据');
      }
      final page = await fetch('live_chat/get_live_chat',{'continuation':cursor});
      if (closed()) return Duration.zero;
      final stream = _map(_map(page['continuationContents'])['liveChatContinuation']);
      final next = _next(stream);
      if (next == null) throw const Failure(Problem.unavailable,'YouTube 聊天已结束');
      if (!joined) {
        emit(const ChatEvent(ChatKind.connected,'已连接'));
        joined = true;
      }
      _actions(stream).forEach(emit);
      cursor = next.$1;
      return Duration(milliseconds:next.$2);
    });
  }
}
