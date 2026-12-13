part of 'astra_providers.dart';

/// Index only. Images stay in the asset bundle until they are actually visible.
/// Each step consumes a UTF-16 unit, just like TextSpan and ChatEvent.pictures.
final class _ArtNode {
  final next = <int,_ArtNode>{};
  (int,int)? range;
}

final class _ArtCodes {
  _ArtCodes(this.site);
  final String site;
  late final file = 'assets/chat/$site.pack';
  late final local = Uri(scheme:'asset',path:'/$file');
  final root = _ArtNode();

  static Future<_ArtCodes> load(String site, Future<String> Function(String) fetch) async {
    final table = _ArtCodes(site);
    try {
      final text = await fetch('assets/chat/$site.json').timeout(const Duration(seconds:2));
      if (text.length > 131072) return table;
      for (final row in _map(jsonDecode(text)).entries.take(2048)) {
        if (row.key.isEmpty || row.key.length > 64) continue;
        if (row.value case [int offset, int size]) {
          if (offset < 0 || size <= 0 || offset + size > 4194304) continue;
          var node = table.root;
          for (final unit in row.key.codeUnits) {
            node = node.next.putIfAbsent(unit, _ArtNode.new);
          }
          node.range = (offset,size);
        }
      }
    } catch (_) {
      // Missing or incompatible artwork must not end a chat subscription.
    }
    return table;
  }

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
        pictures.add(named.current);
        i = named.current.end;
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
        if (node.range != null) {
          end = j+1;
          match = node.range;
        }
      }
      if (match == null) {
        i++;
      } else {
        pictures.add(ChatEmote(i,end,local,asset:file,range:match));
        i = end;
        added = true;
      }
    }
    return added ? e.withPictures(List.unmodifiable(pictures)) : e;
  }
}

final class _IllustratedChat implements LiveChat {
  _IllustratedChat(this.site,this.source,this.fetch);
  final String site;
  final LiveChat source;
  final Future<String> Function(String) fetch;
  late final _loading = _ArtCodes.load(site,fetch);
  _ArtCodes? _ready;

  @override
  Stream<ChatEvent> listen(RoomId id) {
    if (id.source != site) throw const Failure(Problem.malformed,'弹幕平台不匹配');
    // Subscribe immediately. Only the first message with text waits for the
    // small index. asyncMap preserves deletion and reconnect order.
    return source.listen(id).asyncMap<ChatEvent>((event) {
      if (event.kind != ChatKind.text && event.kind != ChatKind.highlight) return event;
      final loaded = _ready;
      if (loaded != null) return loaded.decorate(event);
      return _loading.then((table) {
        _ready = table;
        return table.decorate(event);
      });
    });
  }
}
