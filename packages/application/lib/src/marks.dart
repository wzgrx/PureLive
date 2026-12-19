import 'package:astra_contracts/astra_contracts.dart';

/// Sender IDs belong to a platform, independent of the current broadcast.
class SenderMarks {
  SenderMarks(this.library) { reload(); }
  final Library library;
  final _items = <String,SenderMark>{};
  Iterable<SenderMark> get all => _items.values;

  void reload() {
    _items.clear();
    for (final entry in SenderMark.clean(library.preference('markedChatUsers'))) {
      _items[entry.key] = entry;
    }
  }

  SenderMark? find(String source,String id) => _items[SenderMark.identity(source,id)];

  void save(SenderMark mark, {bool remove = false}) {
    reload();
    final next = {..._items};
    if (remove) {
      next.remove(mark.key);
    } else {
      if (!mark.valid) throw const Failure(Problem.malformed,'缺少可用的用户标识');
      next[mark.key] = mark;
    }
    if (next.length > SenderMark.limit) throw const Failure(Problem.unavailable,'已达到标记上限');
    library.setPreference('markedChatUsers',[for (final item in next.values) item.data]);
    _items..clear()..addAll(next);
  }
}
