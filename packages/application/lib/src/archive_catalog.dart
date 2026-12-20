import 'dart:collection';
import 'package:astra_contracts/astra_contracts.dart';

/// A calendar filter uses local day boundaries even over a clock change.
final class ArchiveFilter {
  ArchiveFilter(String words,{DateTime? start,DateTime? end})
      : terms=Set<String>.unmodifiable(words.toLowerCase().split(RegExp(r'\s+')).where((t)=>t.isNotEmpty)),
        from=start==null?null:DateTime(start.year,start.month,start.day),
        until=end==null?null:DateTime(end.year,end.month,end.day+1);
  final Set<String> terms;
  final DateTime? from,until;
  bool get active=>terms.isNotEmpty || from!=null || until!=null;

  bool matches(Room room,DateTime? at) {
    if (terms.isNotEmpty) {
      final label=(room.title+' '+room.name).toLowerCase();
      if (!terms.every(label.contains)) return false;
    }
    if (from==null && until==null) return true;
    return at!=null && (from==null || !at.isBefore(from!)) &&
        (until==null || at.isBefore(until!));
  }
}

/// Own the cursor independently of the visible order or search terms. A raw
/// page may advance the server cursor but contribute no visible recordings.
final class ArchiveCatalog {
  ArchiveCatalog(this.api,Room creator):owner=creator,_listing=null;
  ArchiveCatalog.douyu(this.api,DouyuListing listing):owner=listing.author,_listing=listing;
  ArchiveCatalog.history(this.api,List<RecentVisit> visits):owner=null,_listing=null {
    for (final visit in visits) {
      final room=visit.room;
      if (room.id.source!='replay' || !room.id.value.startsWith('douyu:')) continue;
      _loaded[room.id]=room;
      _viewed[room.id]=visit.seen;
    }
    _more=false;
  }
  final ReplayDirectory api;
  final Room? owner;
  final DouyuListing? _listing;
  final _viewed=<RoomId,DateTime?>{};
  DateTime? timestamp(Room item)=>_viewed.containsKey(item.id)?_viewed[item.id]:item.started;
  ReplayShelf? _shelf;
  ({String uid,int revision,String key})? _previous;
  Room? get resolvedOwner=>_shelf?.creator??owner;
  ReplayCollection? _collection;
  bool _all=false;
  // Keep a stalled collection's next page while the others continue.
  final _held=Queue<({ReplayCollection group,int page,int empty})>();
  final _byGroup=<String,Set<RoomId>>{};
  final _rounds=Queue<({ReplayCollection group,int page,int empty})>();
  bool get allCollections=>_all;
  bool get canDefer=>!_busy && _rounds.isNotEmpty && (_rounds.length>1 || _held.isNotEmpty);

  void defer() {
    if (!canDefer) return;
    // The last active collection failed. An explicit skip can still try a
    // previously stalled collection without discarding the failed page.
    if (_rounds.length==1) _rounds.addLast(_held.removeFirst());
    _rounds.addLast(_rounds.removeFirst());
  }
  final _loaded=<RoomId,Room>{};
  bool contains(Room room)=>identical(_loaded[room.id],room);
  final _arrivals=<RoomId>{};
  bool addedOnLastPage(Room room)=>_arrivals.contains(room.id);
  int _version=0,_page=0,_empty=0;
  bool _more=true,_busy=false,_disposed=false;

  bool get busy=>_busy;
  int get length=>_loaded.length;
  bool get awaitingFirstPage=>!_disposed && _more && _page==0;
  bool get atLimit=>_more && _page>=10000;
  bool get canContinue=>!_disposed && _more && !atLimit &&
      (_empty>=3 || _rounds.isEmpty && _held.isNotEmpty);
  bool get repeated=>canContinue || atLimit;
  bool get more=>!_disposed && _more && !repeated;

  // Only an explicit user gesture releases a stalled cursor. A rebuild,
  // scroll, filter change or route return must not restart network reads.
  void continueScan() {
    if (busy || !canContinue) return;
    _empty=0;
    _rounds.addAll(_held);
    _held.clear();
  }
  List<ReplayCollection> get collections=>_shelf?.collections??const [];
  ReplayCollection? get collection=>_collection;

  void _clear() {
    _version++;
    _page=_empty=0;
    _more=true;
    _busy=false;
    _loaded.clear();
    _arrivals.clear();
    _added.clear();
    _filter=null;
    _visible=const [];
    _viewed.clear();
    _rounds.clear();
    _byGroup.clear();
    _held.clear();
  }

  void refresh() {
    final shelf=_shelf;
    final choice=_all?ReplayShelf.allKey:_collection?.key;
    if (shelf!=null && choice!=null) {
      _previous=(uid:shelf.uid,revision:shelf.revision,key:choice);
    }
    _clear();
    _shelf=null;
    _all=false;
    _collection=null;
  }

  // Each request reads one page. Even a large author directory never fans
  // out into simultaneous requests. Defer a failed group without losing it.
  void _startRounds() {
    if (!_all) return;
    for (final group in collections) {
      _rounds.add((group:group,page:1,empty:0));
    }
  }

  void select(ReplayCollection? next) {
    if (next==null && (_all || collections.length<2) ||
        next!=null && (!collections.contains(next) || _collection?.key==next.key)) return;
    _clear();
    _all=next==null;
    _collection=next;
    _shelf?.remember?.call(next?.key??ReplayShelf.allKey);
    _startRounds();
  }

  void dispose() {
    _disposed=true;
    _clear();
    _shelf=null;
    _collection=null;
  }

  // Keep the last committed page, including the next turn of each collection.
  // An outstanding shelf lookup also sees current() turn false between pages.
  void cancelPending() {
    if (!_busy) return;
    _version++;
    _busy=false;
  }

  // Douyu searches and uploads can repeat a card on a later page with
  // additional metadata. Never join different videos or conflicting authors.
  Room _douyuDetails(Room prior,Room next) {
    final id=prior.id;
    if (_listing==null || id!=next.id || id.source!='replay' ||
        !id.value.startsWith('douyu:') || prior.userId.isNotEmpty &&
        next.userId.isNotEmpty && prior.userId!=next.userId) return prior;
    final author=next.userId.isEmpty?prior.userId:next.userId;
    final name=next.name.isEmpty || next.name=='斗鱼'?prior.name:next.name;
    final title=next.title.isEmpty || next.title=='斗鱼回放 · '+id.value.substring('douyu:'.length)
        ?prior.title:next.title;
    final date=next.started??prior.started;
    final cover=next.cover??prior.cover;
    final length=next.group.isEmpty?prior.group:next.group;
    if (author==prior.userId && name==prior.name && title==prior.title &&
        date==prior.started && cover==prior.cover && length==prior.group) return prior;
    return Room(id,name:name,title:title,userId:author,started:date,cover:cover,
        group:length,status:prior.status,fromArchive:prior.fromArchive || next.fromArchive);
  }

  Future<void> next() async {
    if (_disposed || busy || !more) return;
    final generation=++_version;
    bool current()=>!_disposed && _version==generation;
    _busy=true;
    try {
      final source=api;
      final ReplayBatch batch;
      final listing=_listing;
      if (listing!=null && source is DouyuVideos) {
        var query=listing;
        final creator=listing.author;
        if (creator!=null && listing.uploads && listing.query.isEmpty && source is PagedReplays) {
          // Do not resolve the room again on every page or switch authors
          // in the middle of an upload list. Refresh clears this binding.
          final resolved=_shelf??await source.replayShelf(creator,current:current);
          if (!current()) return;
          _shelf=resolved;
          query=DouyuListing.uploadsFor(resolved);
        }
        batch=await (source as DouyuVideos).douyuVideos(query,_page+1);
      } else if (owner==null) {
        throw const Failure(Problem.unsupported,'平台暂无回放');
      } else if (source is PagedReplays) {
        final snapshot=_shelf??await source.replayShelf(owner!,current:current);
        if (!current()) return;
        if (_shelf==null) {
          final prior=_previous;
          _previous=null;
          final saved=prior!=null && prior.uid==snapshot.uid && prior.revision==snapshot.revision &&
              (prior.key==ReplayShelf.allKey && snapshot.collections.length>1 ||
                  snapshot.collections.any((group)=>group.key==prior.key))
              ?prior.key:snapshot.preferred;
          _shelf=snapshot;
          _all=saved==ReplayShelf.allKey && collections.length>1;
          _collection=_all?null:snapshot.collections.where((x)=>x.key==saved).firstOrNull??snapshot.initial;
          _startRounds();
        }
        final turn=_rounds.firstOrNull;
        final page=turn?.page??(_page+1),group=turn?.group??_collection;
        batch=source is ScopedReplayBatches
            ?await source.replayBatch(snapshot,page,collection:group,current:current)
            :await source.replayBatch(snapshot,page,collection:group);
      } else {
        final items=await source.archives(owner!,_page+1);
        batch=(items:items,more:items.isNotEmpty);
      }
      if (!current()) return;
      final before=length;
      _arrivals.clear();
      for (final item in batch.items) {
        final prior=_loaded[item.id];
        if (prior!=null) {
          final updated=_douyuDetails(prior,item);
          if (!identical(prior,updated)) {
            _loaded[item.id]=updated;
            // Re-filter and re-sort in place on the next read. An updated
            // card must not count as a new ID for the repeated-page limit.
            _filter=null;
            _added.clear();
          }
          continue;
        }
        _loaded[item.id]=item;
        _arrivals.add(item.id);
        if (_filter!=null) _added.add(item);
      }
      _page++;
      if (_rounds.isNotEmpty) {
        final turn=_rounds.removeFirst();
        // Overlap across collections is expected. Detect repeats within each
        // collection so a broken source cannot hide the remaining groups.
        final seen=_byGroup.putIfAbsent(turn.group.key,()=> <RoomId>{});
        final prior=seen.length;
        seen.addAll(batch.items.map((v)=>v.id));
        final empty=seen.length==prior && batch.more?turn.empty+1:0;
        if (batch.more) {
          final queue=empty>=3?_held:_rounds;
          queue.addLast((group:turn.group,page:turn.page+1,empty:empty>=3?0:empty));
        } else {
          _byGroup.remove(turn.group.key);
        }
        _more=_rounds.isNotEmpty || _held.isNotEmpty;
      } else {
        _more=batch.more;
        _empty=length==before && _more?_empty+1:0;
      }
    } catch (_) {
      if (current()) rethrow;
    } finally {
      if (current()) _busy=false;
    }
  }

  ArchiveFilter? _filter;
  bool _newest=true;
  List<Room> _visible=const [];
  final _added=<Room>[];

  // Keep one projection. New pages enter in stable server order, including
  // ties within one broadcast and recordings with no trustworthy date.
  List<Room> visible(ArchiveFilter filter,{required bool newest}) {
    final prior=_filter;
    final same=prior!=null && newest==_newest && prior.from==filter.from &&
        prior.until==filter.until && prior.terms.length==filter.terms.length &&
        prior.terms.containsAll(filter.terms);
    if (same && _added.isEmpty) return _visible;
    int compare(Room a,Room b) {
      final left=timestamp(a),right=timestamp(b);
      if (left==null) return right==null?0:1;
      if (right==null) return -1;
      return newest?right.compareTo(left):left.compareTo(right);
    }
    final input=same?_added:_loaded.values;
    final page=input.where((r)=>filter.matches(r,timestamp(r))).indexed.toList();
    page.sort((a,b) {
      final order=compare(a.$2,b.$2);
      return order==0?a.$1.compareTo(b.$1):order;
    });
    _added.clear();
    _filter=filter;
    _newest=newest;
    if (!same || _visible.isEmpty) {
      _visible=List<Room>.unmodifiable(page.map((row)=>row.$2));
    } else if (page.isNotEmpty) {
      final merged=<Room>[];
      var previous=0,added=0;
      while (previous<_visible.length && added<page.length) {
        if (compare(_visible[previous],page[added].$2)<=0) {
          merged.add(_visible[previous++]);
        } else {
          merged.add(page[added++].$2);
        }
      }
      merged.addAll(_visible.skip(previous));
      merged.addAll(page.skip(added).map((row)=>row.$2));
      _visible=UnmodifiableListView(merged);
    }
    return _visible;
  }
}
