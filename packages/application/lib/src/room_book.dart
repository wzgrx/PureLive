import 'package:astra_contracts/astra_contracts.dart';

import 'automatic.dart';

enum RoomShelf { following, source, history, recorded, queue }

/// The opening list belongs to a player route. Paging, refreshing the
/// directory, or opening a panel from another window cannot replace it.
final class RoomBook {
  RoomBook(this.store,this.origin) { reload(); }
  final Library store;
  final List<Room> origin;
  late RoomNotes _metadata;
  late String special;
  final shelves=<RoomShelf,List<Room>>{};
  final visits=<RoomId,DateTime>{};
  final queueIndex=<RoomId,int>{};
  List<String>? _tags;
  List<String> get tags=>_tags??=DisplayOrder.labels(_metadata.labels.values.expand((list)=>list).toSet());
  (RoomShelf,String,String?,bool)? _lastFilter;
  List<Room> _lastRows=const [];
  final _searchText=Map<Room,String>.identity();
  String note(Room room)=>_metadata.notes[room.id.key]??'';
  List<String> labels(Room room)=>_metadata.labels[room.id.key]??const [];

  void reload() {
    final library=store;
    final entries=library.favorites;
    _tags=null;
    _searchText.clear();
    _lastFilter=null;
    _lastRows=const [];
    special=RoomOrdering.read(library).special;
    _metadata=library is FollowNotes ? (library as FollowNotes).loadFollowNotes() : (
      labels:{for(final r in entries) r.id.key:library.tagsFor(r.id)},
      notes:{for(final r in entries) r.id.key:library.note(r.id)},
    );
    final List<RecentVisit> seen=library is WatchJournal ? (library as WatchJournal).recentVisits() :
        [for(final r in library.history) (room:r,seen:null)];
    visits.clear();
    for (final item in seen) {
      if(item.seen!=null) visits.putIfAbsent(item.room.id,()=>item.seen!);
    }
    shelves[RoomShelf.following]=[
      for (final state in [Broadcast.live,Broadcast.unknown])
        for(final room in entries) if(room.status==state) room,
    ];
    shelves[RoomShelf.recorded]=entries.where((r)=>r.status==Broadcast.replay).toList();
    shelves[RoomShelf.history]=[for(final item in seen) item.room];
    final ids=<RoomId>{};
    shelves[RoomShelf.source]=[for(final r in origin) if(ids.add(r.id)) r];
    _readQueue();
  }

  void refreshQueue()=>_readQueue();

  void _readQueue() {
    final queue=RoomQueue(store).read();
    if (_lastFilter?.$1==RoomShelf.queue) {
      _lastFilter=null;
      _lastRows=const [];
      _searchText.clear();
    }
    final requiredIds=queue.map((r)=>r.id).toSet();
    final known=<RoomId,Room>{};
    for(final shelf in [RoomShelf.following,RoomShelf.source,RoomShelf.history]) {
      if (requiredIds.isEmpty) break;
      for(final r in shelves[shelf]!) {
        if (requiredIds.remove(r.id)) known[r.id]=r;
        if (requiredIds.isEmpty) break;
      }
    }
    shelves[RoomShelf.queue]=[for(final r in queue) known[r.id]??r];
    queueIndex.clear();
    for(final (index,item) in queue.indexed) {queueIndex[item.id]=index;}
  }

  List<Room> filter(RoomShelf shelf,String search,{String? tag,bool importantFirst=false}) {
    final query=search.trim().toLowerCase();
    final key=(shelf,query,tag,importantFirst);
    final previous=_lastFilter;
    if (previous==key) return _lastRows;
    final all=shelves[shelf]!;
    if (query.isEmpty && tag==null && !importantFirst) {
      _lastFilter=key;
      return _lastRows=all;
    }
    // Extending the query can only remove matches. A different shelf,
    // ordering, tag or a shortened query must start at the original order.
    final base=previous!=null && previous.$1==shelf && query.startsWith(previous.$2) &&
        previous.$3==tag && previous.$4==importantFirst?_lastRows:all;
    final result=<Room>[],others=<Room>[];
    for(final item in base) {
      final badges=labels(item);
      if(tag!=null && !badges.contains(tag)) continue;
      if(query.isNotEmpty && !_searchText.putIfAbsent(item,()=>
          [item.name,item.title,item.id.source,item.id.value,item.group,note(item),...badges]
              .join('\u0000').toLowerCase()).contains(query)) continue;
      if(importantFirst && !badges.contains(special)) {
        others.add(item);
      } else {
        result.add(item);
      }
    }
    _lastFilter=key;
    result.addAll(others);
    return _lastRows=result;
  }

  /// Re-read on every edit. A search result index is not a queue index.
  void edit(Room room,{int? move,bool remove=false}) {
    final queue=RoomQueue(store);
    final values=queue.read();
    final at=values.indexWhere((r)=>r.id==room.id);
    if(remove) {
      values.removeWhere((r)=>r.id==room.id);
    } else if(move!=null) {
      if(at>=0 && at+move>=0 && at+move<values.length) {
        final entry=values.removeAt(at);
        values.insert(at+move,entry);
      }
    } else {
      queue.add([room]);
      _readQueue();
      return;
    }
    queue.replace(values);
    _readQueue();
  }
}
