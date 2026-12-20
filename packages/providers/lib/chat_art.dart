part of 'astra_providers.dart';

/// Index only. Images stay in the asset bundle until they are actually visible.
/// Each step consumes a UTF-16 unit, just like TextSpan and ChatEvent.pictures.
final class _ArtNode {
  final next = <int,_ArtNode>{};
  (int,int)? range;
  bool symbol=false;
}

final class _ArtCodes {
  _ArtCodes(this.site);
  final String site;
  late final file = 'assets/chat/$site.pack';
  late final local = Uri(scheme:'asset',path:'/$file');
  final root = _ArtNode();

  _ArtNode _node(String code) {
    var node=root;
    for (final unit in code.codeUnits) {
      node=node.next.putIfAbsent(unit,_ArtNode.new);
    }
    return node;
  }

  // If the asset index itself is unavailable, recognise only exact bracket
  // codes verified in that platform's shipped pack. No naked word matching.
  factory _ArtCodes.reactions(String site) {
    final table=_ArtCodes(site);
    final words=switch (site) {
      'douyin'=>const ['[赞]','[鼓掌]','[点赞]','[爱心]','[比心]','[微笑]','[强]'],
      'kuaishou'=>const ['[赞]','[鼓掌]','[点赞]','[爱心]','[比心]','[微笑]'],
      'bilibili'=>const ['[赞]','[鼓掌]','[比心]','[微笑]'],
      'douyu'=>const ['[鼓掌]','[点赞]','[比心]','[微笑]','[强]'],
      'huya'=>const ['[赞]','[爱心]'],
      'xiaohongshu'=>const ['[赞R]','[点赞R]','[鼓掌R]'],
      _=>const <String>[],
    };
    for (final word in words) { table._node(word).symbol=true; }
    return table;
  }

  static Future<_ArtCodes> load(String site, Future<String> Function(String) fetch) async {
    final table = _ArtCodes(site);
    try {
      final text = await fetch('assets/chat/$site.json').timeout(const Duration(seconds:2));
      if (text.length > 131072) return table;
      for (final row in _map(jsonDecode(text)).entries.take(2048)) {
        if (row.key.isEmpty || row.key.length > 64) continue;
        if (row.value case [int offset, int size]) {
          if (offset < 0 || size <= 0 || offset + size > 4194304) continue;
          table._node(row.key).range = (offset,size);
        }
      }
    } catch (_) {
      // Missing or incompatible artwork must not end a chat subscription.
    }
    return table;
  }

  (int,int)? _exact(String text,int start,int end) {
    var node=root;
    for (var i=start;i<end;i++) {
      final child=node.next[text.codeUnitAt(i)];
      if (child==null) return null;
      node=child;
    }
    return node.range;
  }

  // Match the complete bracket before considering bare names. In
  // particular, Bilibili has both a bare 赞 and a distinct [赞] sticker.
  static final _bracket=RegExp(r'\[[^\[\]\n]{1,16}\]');

  ChatEvent decorate(ChatEvent e) {
    final text = e.text;
    if (text.isEmpty || text.length > 8192 || root.next.isEmpty) return e;
    final named = e.pictures.iterator;
    var hasNamed = named.moveNext();
    final pictures = <ChatEmote>[];
    var added = false;
    for (var i = 0; i < text.length && pictures.length < 24;) {
      // Room-specific emotes take precedence, even over a longer local code.
      if (hasNamed && named.current.start == i) {
        final item=named.current;
        final fallback=item.asset==null && item.end-i<=64?_exact(text,i,item.end):null;
        if (fallback==null) {
          pictures.add(item);
        } else {
          // Keep both candidates only for an exact code in this platform's
          // pack. A symbol-only mark can now acquire its bundled image.
          pictures.add(ChatEmote(i,item.end,item.symbolOnly?local:item.url,asset:file,range:fallback));
          added=true;
        }
        i = item.end;
        hasNamed = named.moveNext();
        continue;
      }
      final limit = hasNamed ? named.current.start : text.length;
      var end = i;
      (int,int)? match;
      var node = root;
      for (var j = i; j < limit; j++) {
        final next = node.next[text.codeUnitAt(j)];
        if (next == null) break;
        node = next;
        if (node.range != null || node.symbol) {
          end = j+1;
          match = node.range;
        }
      }
      if (end==i) {
        final unknown=text.codeUnitAt(i)==0x5b?_bracket.matchAsPrefix(text,i):null;
        // An explicit platform span inside the token still has precedence.
        i=unknown==null?i+1:(unknown.end<=limit?unknown.end:limit);
      } else {
        pictures.add(match==null ? ChatEmote.symbol(i,end) :
            ChatEmote(i,end,local,asset:file,range:match));
        i = end;
        added = true;
      }
    }
    return added ? e.withPictures(List.unmodifiable(pictures)) : e;
  }
}

final class _IllustratedChat implements BroadcastChat {
  _IllustratedChat(this.site,this.source,this.fetch);
  final String site;
  final LiveChat source;
  final Future<String> Function(String) fetch;
  Future<_ArtCodes>? _loading;
  _ArtCodes? _ready;
  final _retry=Stopwatch();
  late final _reactions=_ArtCodes.reactions(site);

  Future<_ArtCodes> _readIndex() async {
    try {
      final table=await _ArtCodes.load(site,fetch);
      if (table.root.next.isEmpty) {
        _retry..reset()..start();
        return _reactions;
      }
      _ready=table;
      _retry.stop();
      return table;
    } finally {
      _loading=null;
    }
  }

  @override
  ChatBroadcast? address(Room playback)=>source.addressFor(playback);

  @override
  Stream<ChatEvent> listenFor(ChatBroadcast broadcast)=>_decorate(broadcast.room,broadcast);

  @override
  Stream<ChatEvent> listen(RoomId id)=>_decorate(id,null);

  Stream<ChatEvent> _decorate(RoomId id,ChatBroadcast? target) {
    if (id.source != site) throw const Failure(Problem.malformed,'弹幕平台不匹配');
    // Subscribe immediately. Only the first message with text waits for the
    // small index. asyncMap preserves deletion and reconnect order.
    return source.openChat(id,target).asyncMap<ChatEvent>((event) {
      if (event.kind==ChatKind.connected && _ready==null && _loading==null &&
          (!_retry.isRunning || _retry.elapsed>=const Duration(seconds:20))) {
        // Load the small table in the gap before the first message. Never
        // delay a connection, withdrawal or metadata event for this read.
        _loading=_readIndex();
      }
      if (event.kind != ChatKind.text && event.kind != ChatKind.highlight) return event;
      final loaded = _ready;
      if (loaded != null) return loaded.decorate(event);
      // A TV returning from the background can miss the first asset
      // deadline. A failed read is neither permanent nor retried per row.
      if (_retry.isRunning && _retry.elapsed<const Duration(seconds:20)) return _reactions.decorate(event);
      return (_loading??=_readIndex()).then((table)=>table.decorate(event));
    });
  }
}
