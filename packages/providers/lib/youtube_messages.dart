part of 'astra_providers.dart';

/// Read live chat with the web client version and cursor returned for this
/// exact watch page. A replay or a page without live chat has no subscription.
class YouTubeMessages extends _ProgrammeChat {
  YouTubeMessages(this.site,{this.all});
  final bool Function()? all;
  final YouTubeLive site;

  @override
  ChatBroadcast address(Room playback) {
    final video=YouTubeAddress.selected(playback);
    final owner=site._ownerOf(playback);
    return (room:playback.chatRoom,channel:owner,anchor:owner,occurrence:video,
        started:video.isEmpty?playback.started:null,replay:playback.status==Broadcast.replay);
  }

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

  // Continuations are opaque. Only use a complete value returned by this page.
  static String _cursor(Object? raw) =>
      raw is String && raw.length<=32768 && raw.trim().isNotEmpty ? raw : '';

  ({String cursor,int delay,bool reload})? _next(Json raw) {
    for (final item in _rows(raw['continuations'])) {
      for (final mode in item.entries) {
        final entry = _map(mode.value);
        final key = _cursor(entry['continuation']);
        if (key.isEmpty) continue;
        final ms=entry['timeoutMs'];
        return (cursor:key,delay:ms is int && ms>=0?ms.clamp(1000,5000).toInt():5000,
            reload:mode.key=='reloadContinuationData');
      }
    }
    return null;
  }

  static String _allChat(Json live) {
    final menu=_map(_map(_map(live['header'])['liveChatHeaderRenderer'])['viewSelector']);
    for (final choice in _rows(_map(menu['sortFilterSubMenuRenderer'])['subMenuItems'])) {
      final title=_str(choice['title']).toLowerCase();
      if (choice['id']!='LIVE_CHAT' && !const {'live chat','实时聊天','实时聊天消息',
          '即時通訊','即時聊天室','すべてのチャット'}.contains(title)) continue;
      if (choice['selected']==true) return '';
      return _cursor(_map(_map(choice['continuation'])['reloadContinuationData'])['continuation']);
    }
    return '';
  }

  static const _pictures = ['ytimg.com','googleusercontent.com','ggpht.com','youtube.com'];

  static Uri? _image(Object? sources,{bool gift=false}) {
    Uri? result;
    var largest=-1;
    for (final image in _rows(sources).take(32)) {
      final raw=image['url'];
      final url=gift && raw is String && raw.startsWith('https://www.gstatic.com/')
          ?_chatImage(raw,const ['www.gstatic.com']):_chatImage(raw,_pictures);
      final width=_number(image['width']);
      if (url!=null && width>=largest) {
        result=url;
        largest=width;
      }
    }
    return result;
  }

  static (String,List<ChatEmote>) _content(Object? node) {
    final message = _map(node);
    if (message['runs'] is! List) {
      final content=message['simpleText']??message['content'];
      return (content is String?content.trim():'',const <ChatEmote>[]);
    }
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
        buf.write((isCustom && label.isNotEmpty) || code.isEmpty ? label : code);
        if (!isCustom || buf.length == begin || marks.length >= 24) continue;
        final picture = _image(_map(symbol['image'])['thumbnails']);
        if (picture != null) marks.add(ChatEmote(begin,buf.length,picture));
      }
    }
    return (buf.toString(),marks);
  }

  static const _tierSeconds={
    0xff00bfa5:120,0xffffb300:300,0xffe65100:600,0xffc2185b:1800,0xffd00000:3600,
  };

  static DateTime? _sent(Json row) {
    final micros=_number(row['timestampUsec']);
    return micros>0 && micros<8000000000000000?DateTime.fromMicrosecondsSinceEpoch(micros):null;
  }

  static String _identifier(Object? value)=>value is String?value.trim():'';

  ChatEvent? _item(Json item,Map<String,int> durations,DateTime received,{DateTime? pinnedUntil}) {
    for (final part in item.entries) {
      final type = part.key;
      final row = _map(part.value);
      final id = _identifier(row['id']);
      final user = _content(row['authorName']).$1;
      final uid = _identifier(row['authorExternalChannelId']);
      final (text,marks) = _content(row['message']);
      switch (type) {
        case 'liveChatTextMessageRenderer':
          if (text.trim().isEmpty || text.length > 8192) return null;
          return ChatEvent(ChatKind.text,text,id:id,author:user,senderId:uid,emotes:marks,sentAt:_sent(row));
        case 'liveChatPaidMessageRenderer' || 'liveChatPaidStickerRenderer':
          final amount = _content(row['purchaseAmountText']).$1;
          final sticker = _map(row['sticker']);
          final description = _str(_map(_map(sticker['accessibility'])['accessibilityData'])['label']);
          final image = _image(sticker['thumbnails']);
          final body = text.isNotEmpty ? text : _firstLabel([description,if (image!=null) '超级贴纸']);
          if (body.isEmpty && amount.isEmpty) return null;
          final shown = [if (amount.isNotEmpty) amount, if (body.isNotEmpty) body].join(' · ');
          final shift = shown.length-body.length;
          final sent=_sent(row);
          final start=sent??received;
          final tier=type=='liveChatPaidStickerRenderer'?row['backgroundColor']:row['headerBackgroundColor'];
          final seconds=durations[id]??_tierSeconds[tier]??60;
          return ChatEvent(ChatKind.highlight,shown,id:id,author:user,senderId:uid,
            sentAt:sent,estimatedStart:start,priceLabel:amount.length<=64?amount.trim():'',
            replayed:pinnedUntil!=null,expiresAt:pinnedUntil??start.add(Duration(seconds:seconds)),
            emotes:[
              if (image != null && body.isNotEmpty && text.isEmpty) ChatEmote(shift,shown.length,image),
              for (final e in marks) ChatEmote(shift+e.start,shift+e.end,e.url),
            ]);
        case 'giftMessageViewModel':
          final body = _content(row['text']).$1.trim();
          if (body.isEmpty) return null;
          // S12 supplies one gift and a localized sentence, with no price.
          // Only the recorded English wording identifies a separate name.
          final name=body.startsWith('sent ')?body.substring(5).trim():'';
          final image = _image(_map(row['giftImage'])['sources'],gift:true);
          return ChatEvent(ChatKind.gift,name.isEmpty?body:name+' ×1',
            id:id,senderId:uid,author:user,sentAt:_sent(row),gift:GiftDetail(name:name,count:1,icon:image));
        case 'liveChatMembershipItemRenderer' ||
              'liveChatSponsorshipsGiftPurchaseAnnouncementRenderer' ||
              'liveChatSponsorshipsGiftRedemptionAnnouncementRenderer':
          final header=_map(_map(row['header'])['liveChatSponsorshipsHeaderRenderer']);
          final receivedGift=type=='liveChatSponsorshipsGiftRedemptionAnnouncementRenderer';
          final primary=type=='liveChatMembershipItemRenderer'?
              _content(row['headerPrimaryText']).$1.trim():_content(header['primaryText']).$1.trim();
          final sub=type=='liveChatMembershipItemRenderer'?_content(row['headerSubtext']).$1.trim():'';
          final label=primary.isEmpty?sub:sub.isEmpty?primary:primary+'（'+sub+'）';
          if (receivedGift?text.trim().isEmpty:label.isEmpty) return null;
          final prefix=receivedGift?'':text.isEmpty?label:label+'：';
          final sent=_sent(row);
          return ChatEvent(ChatKind.system,prefix+text,id:id,senderId:uid,membership:!receivedGift,
            sentAt:sent,estimatedStart:sent,author:_firstLabel([user,_content(header['authorName']).$1]),
            emotes:[for (final e in marks) ChatEmote(prefix.length+e.start,prefix.length+e.end,e.url)]);
      }
    }
    return null;
  }

  static ChatEvent? _removal(Json action) {
    for (final field in const ['removeChatItemAction','markChatItemAsDeletedAction']) {
      final id=_identifier(_map(action[field])['targetItemId']);
      if (id.isNotEmpty) return ChatEvent(ChatKind.deletion,'',id:id);
    }
    for (final field in const ['removeChatItemByAuthorAction','markChatItemsByAuthorAsDeletedAction']) {
      final sender=_identifier(_map(action[field])['externalChannelId']);
      if (sender.isNotEmpty) return ChatEvent(ChatKind.deletion,'',senderId:sender);
    }
    return null;
  }

  // Never replay additions from history. Forward moderation even on a reload,
  // and on joining recover only the ticker items that are still active.
  Iterable<ChatEvent> _snapshot(Json data,DateTime received,{required bool joining}) sync* {
    final found=<(int,ChatEvent)>[];
    final seen=<String>{};
    final removed=<String>{};
    final clearedAt=<String,int>{};
    for (final (index,action) in _rows(data['actions']).take(1536).indexed) {
      final removal=_removal(action);
      if (removal!=null) {
        if (removal.id.isNotEmpty) {
          removed.add(removal.id);
        } else {
          clearedAt[removal.senderId]=index;
        }
        yield removal;
        continue;
      }
      if (!joining) continue;
      final card=_map(_map(action['addLiveChatTickerItemAction'])['item']);
      final sticker=card['liveChatTickerPaidStickerItemRenderer'] is Json;
      final ticker=_map(card[sticker?'liveChatTickerPaidStickerItemRenderer':'liveChatTickerPaidMessageItemRenderer']);
      final left=ticker['durationSec'];
      if (left is! int || left<=0 || left>86400) continue;
      final show=_map(_map(ticker['showItemEndpoint'])['showLiveChatItemEndpoint']);
      final type=sticker?'liveChatPaidStickerRenderer':'liveChatPaidMessageRenderer';
      final paid=_map(_map(show['renderer'])[type]);
      if (paid.isEmpty) continue;
      final event=_item({type:paid},const {},received,
          pinnedUntil:received.add(Duration(seconds:left)));
      if (event==null || event.id.isNotEmpty && !seen.add(event.id)) continue;
      found.add((index,event));
    }
    found.sort((a,b) {
      final order=a.$2.estimatedStart!.compareTo(b.$2.estimatedStart!);
      return order==0?a.$1.compareTo(b.$1):order;
    });
    for (final (index,event) in found) {
      if (removed.contains(event.id) || (clearedAt[event.senderId]??-1)>index) continue;
      yield event;
    }
  }

  Iterable<ChatEvent> _actions(Json data,DateTime received) sync* {
    final actions = _rows(data['actions']).take(1536);
    final durations = <String,int>{};
    for (final action in actions) {
      if (action['addLiveChatTickerItemAction'] == null) continue;
      final card = _map(_map(action['addLiveChatTickerItemAction'])['item']);
      for (final raw in card.values.whereType<Json>()) {
        final id = _identifier(raw['id']);
        final seconds = raw['fullDurationSec'];
        if (id.isNotEmpty && seconds is int && seconds > 0 && seconds<=86400) durations[id] = seconds;
      }
    }
    for (final action in actions) {
      final item=_removal(action)??_item(_map(_map(action['addChatItemAction'])['item']),durations,received);
      if (item!=null) yield item;
    }
  }

  @override
  Stream<ChatEvent> _listenBound(RoomId id,ChatBroadcast? expected) {
    if (id.source!=site.id || !site.valid(id.value)) {
      throw const Failure(Problem.malformed,'房间标识无效');
    }
    final selected=expected?.occurrence??'';
    final owner=expected?.channel??'';
    if (expected!=null && (expected.room!=id || expected.replay ||
        selected.isNotEmpty && !YouTubeAddress.video.hasMatch(selected) ||
        owner.isNotEmpty && !YouTubeAddress.channel.hasMatch(owner))) {
      throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
    }
    final code=selected.isNotEmpty?selected:owner.isNotEmpty?owner:id.value;
    final web = site.http;
    if (web is! JsonPoster) throw const Failure(Problem.unsupported,'没有实时聊天');
    final post = web as JsonPoster;
    final profile=site._profileVersion;
    final showAll = all?.call() == true;
    String cursor='',preferred='',viewerCursor='';
    var history=true,watchLoaded=false;
    late String video,version,channel;
    int? firstViewers;
    final viewerAge=Stopwatch();
    var viewerBusy=false,viewerEnabled=true,failures=0;
    bool joined = false;
    Future<Json> fetch(String action,Json args) async {
      if (profile!=site._profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
      final body = await post.postJson(Uri.https(site.home,'/youtubei/v1/' + action,{'prettyPrint':'false'}),{
        'context':{'client':{'clientName':'WEB','clientVersion':version,'hl':'zh-CN'}},
        ...args,
      },headers:{...site.headers,'Origin':'https://www.youtube.com','X-YouTube-Client-Name':'1',
        'X-YouTube-Client-Version':version,'Referer':'https://www.youtube.com/watch?v=' + video});
      if (profile!=site._profileVersion) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
      final answer=_looseJson(body);
      if (answer is! Json) throw const FormatException('YouTube chat response');
      return answer;
    }
    Future<Json> poll(String value) async {
      final page=await fetch('live_chat/get_live_chat',{'continuation':value});
      return _map(_map(page['continuationContents'])['liveChatContinuation']);
    }
    // Audience and chat have separate continuations. Only a live counter in
    // the viewership update belongs to this video, never the total views of
    // an ended show or the count on a recommendation.
    Future<void> refreshViewers(void Function(ChatEvent) emit,bool Function() closed) async {
      viewerBusy=true;
      try {
        final update=await fetch('updated_metadata',
            viewerCursor.isEmpty?{'videoId':video}:{'continuation':viewerCursor});
        if (closed() || profile!=site._profileVersion) return;
        viewerCursor='';
        for (final item in _map(update['continuation']).values) {
          final next=_cursor(_map(item)['continuation']);
          if (next.isNotEmpty) {
            viewerCursor=next;
            break;
          }
        }
        for (final action in _rows(update['actions']).take(128)) {
          final current=_map(action['updateViewershipAction']);
          final count=_map(_map(current['viewCount'])['videoViewCountRenderer']);
          if (count['isLive']!=true) continue;
          final viewers=site._watchingNow(count['viewCount'],explicit:true);
          if (viewers==null) continue;
          emit(ChatEvent(ChatKind.audience,'在线观众',amount:viewers));
          break;
        }
      } catch (error) {
        viewerCursor='';
        if (error is Failure && (const {401,403,429}.contains(error.httpStatus) ||
            const {Problem.login,Problem.throttled,Problem.unsupported,Problem.cancelled}.contains(error.kind))) {
          viewerEnabled=false;
        }
      } finally {
        viewerAge.reset();
        viewerBusy=false;
      }
    }

    Future<Json?> read(bool Function() closed) async {
      Json? live;
      if (!watchLoaded) {
        // Keep the public channel as the local identity while pinning both
        // player and recorder retries to the selected video, not /live.
        final watch=site._requirePlaying(await site._readProgramme(site.stub(id.value),code));
        if (closed()) return null;
        final room=watch.room,html=watch.page;
        video=room.broadcastId;
        channel=room.userId;
        firstViewers=room.online;
        _matchShow(expected,video,owner:room.userId);
        if (owner.isNotEmpty && room.userId!=owner ||
            selected.isEmpty && expected?.started!=null && room.started!=expected?.started) {
          throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
        }
        version = RegExp(r'"(?:INNERTUBE_CLIENT_VERSION|INNERTUBE_CONTEXT_CLIENT_VERSION)"\s*:\s*"([0-9.]{4,48})"')
            .firstMatch(html)?[1] ?? '';
        if (!YouTubeLive._video.hasMatch(video) || version.isEmpty) {
          throw const Failure(Problem.unavailable,'直播页缺少公开聊天参数');
        }
        final initial=_YouTubeRoomLookup._readObject(_YouTubeRoomLookup._initialPage,html);
        live=_renderer(initial);
        watchLoaded=true;
      }
      if (cursor.isEmpty) {
        if (live==null || live['isReplay']!=true && _next(live)==null) {
          final page=await fetch('next',{'videoId':video});
          if (closed()) return null;
          final current=_str(_map(_map(page['currentVideoEndpoint'])['watchEndpoint'])['videoId']);
          if (current.isNotEmpty && current!=video) {
            throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
          }
          firstViewers=site._watchMetadata(page,channel).viewers??firstViewers;
          live=_renderer(page);
        }
        if (live == null || live['isReplay'] == true) throw const Failure(Problem.unsupported,'没有实时聊天');
        cursor=_next(live)?.cursor??'';
        if (cursor.isEmpty) throw const Failure(Problem.unavailable,'频道未提供聊天数据');
        preferred=showAll?_allChat(live):'';
        if (preferred==cursor) preferred='';
      }
      // Only the page's actual menu selection is eligible. A transient
      // failure keeps it, an explicit rejection restores the original view.
      if (preferred.isNotEmpty) {
        try {
          final answer=await poll(preferred);
          if (_next(answer)!=null) {
            preferred='';
            return answer;
          }
        } on Failure catch (error) {
          if (error.httpStatus!=400) rethrow;
        } on FormatException {
          // A menu that returned no chat still has the original page view.
        }
        preferred='';
        if (closed()) return null;
      }
      return poll(cursor);
    }

    return _pollMessages((emit,closed) async {
      final Json? stream;
      try {
        stream=await read(closed);
      } catch (error) {
        if (closed()) return Duration.zero;
        final status=error is Failure?error.httpStatus:null;
        if (status==401 || status==403) throw Failure(Problem.unsupported,'此频道未开放聊天',httpStatus:status);
        if (status==429) throw const Failure(Problem.throttled,'聊天请求频繁，请稍后再试',httpStatus:429);
        // Keep the last good cursor through a transient outage. Starting
        // over would turn the missed incremental page into hidden history.
        final transient=error is TimeoutException || error is FormatException || error is Failure &&
            (status==null?error.kind==Problem.transport:status==408 || status>=500 && status<600);
        if (!transient || ++failures>=(joined?8:3)) rethrow;
        if (joined && failures==1) emit(const ChatEvent(ChatKind.waiting,'正在重新连接'));
        return const Duration(seconds:2);
      }
      if (closed() || stream==null) return Duration.zero;
      final received=DateTime.now();
      final next = _next(stream);
      if (next!=null && (!joined || failures>0)) emit(const ChatEvent(ChatKind.connected,'已连接'));
      failures=0;
      if (history) {
        if (!joined && next==null) throw const Failure(Problem.unsupported,'YouTube 聊天已结束');
        if (!joined) {
          viewerAge.start();
          final count=firstViewers;
          if (count!=null) emit(ChatEvent(ChatKind.audience,'在线观众',amount:count));
        }
        _snapshot(stream,received,joining:!joined).forEach(emit);
        joined=true;
      } else {
        // The last incremental page can contain messages and retractions
        // even when there is no pointer to another page.
        _actions(stream,received).forEach(emit);
      }
      if (next==null) throw const Failure(Problem.unsupported,'YouTube 聊天已结束');
      cursor=next.cursor;
      history=next.reload;
      // The existing chat scheduler pauses/cancels with its subscription.
      // No separate periodic timer or overlapping metadata requests.
      if (viewerEnabled && !viewerBusy && viewerAge.elapsed>=const Duration(seconds:30)) {
        unawaited(refreshViewers(emit,closed));
      }
      return Duration(milliseconds:next.delay);
    });
  }
}
