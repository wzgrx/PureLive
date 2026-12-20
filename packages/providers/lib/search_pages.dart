part of 'astra_providers.dart';

const RoomSearchPage _noHits=(rooms:<Room>[],more:false);

/// Consumers own their position. A refresh elsewhere (for example the wall
/// picking a first page) must never reset a list that the viewer is reading.
typedef _RoomChunk<T extends Object> = ({List<Room> rooms,T? next});

RoomQuery _roomCursor<T extends Object>(_DirectorySite site,
    Future<_RoomChunk<T>> Function(int,T?) fetch,{
    int limit=200,bool repeated=false,
  }) {
  final version=site._profileVersion;
  final seen=<T>{};
  T? next;
  int position=0;
  RoomSearchPage? last;
  Future<RoomSearchPage>? pending;

  void check() {
    if (site._profileVersion!=version) {
      throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
    }
  }

  Future<RoomSearchPage> load(int page) async {
    final chunk=await fetch(page,next);
    check();
    next=chunk.next;
    final cursor=next;
    final more=page<limit && cursor!=null && (repeated || seen.add(cursor));
    // Commit and release together. A continuation scheduled between the
    // completion of load() and the caller's finally must get its own page.
    position=page;
    pending=null;
    final result=(rooms:List<Room>.unmodifiable(chunk.rooms),more:more);
    last=result;
    return result;
  }

  return (int page) async {
    check();
    if (page<1 || page>limit) return _noHits;
    if (page==position && last!=null) return last!;
    if (page!=position+1 || last?.more==false) return _noHits;
    // A caller timeout need not cancel the provider. Retrying the same
    // page joins that read. A failed response never commits its cursor.
    final flight=pending??=load(page);
    try {
      final result=await flight;
      check();
      return result;
    } finally {
      if (identical(pending,flight)) pending=null;
    }
  };
}

/// Offset feeds can repeat the same page in another order. Use the set
/// of room IDs as a continuation guard, but let a filtered empty page
/// continue if the provider says there is another raw page.
RoomQuery _numberedRooms(_DirectorySite site,Future<RoomSearchPage> Function(int) fetch,
    {required int limit})=>_roomCursor<String>(site,(page,_) async {
  final value=await fetch(page);
  final ids=value.rooms.map((room)=>room.id.value).toSet().toList()..sort();
  return (rooms:value.rooms,next:!value.more?null:ids.isEmpty?'empty-$page':jsonEncode(ids));
},limit:limit);

// Bind the timeout to one page, not the whole search. A retained cursor
// can continue minutes later; a timed-out attempt must remain retired even
// when the user immediately requests the same page again.
RoomQuery _presenterPages(_DirectorySite site,bool Function()? current,
    Future<RoomSearchPage> Function(int,void Function()) load,{required int limit}) {
  return _numberedRooms(site,(number) async {
    final deadline=RequestDeadline(const Duration(seconds:12));
    final version=site._profileVersion;
    void check() {
      if (current?.call()==false || version!=site._profileVersion) {
        throw const Failure(Problem.cancelled,'已取消');
      }
      if (deadline.expired) throw TimeoutException('Search');
    }
    check();
    final page=await load(number,check).timeout(deadline.remaining);
    check();
    return page;
  },limit:limit);
}

/// These providers return presenters (not a list of individual shows) for
/// a keyword. Each tab owns its reader and can paginate independently.
mixin _PresenterSearch on _DirectorySite implements PagedHostSearch,PagedRoomSearch {
  @override
  RoomQuery openHostSearch(String keyword)=>openRoomSearch(keyword);

  @override
  Future<List<HostMatch>> findHosts(String query,{required int page}) async=>[
    for (final room in await search(query,page)) HostMatch.fromRoom(room),
  ];
}

/// Retain the page-number API for tools that read one feed at a time.
mixin _PagedDirectory on _DirectorySite implements PagedRoomDirectory {
  /// A finite result belongs to one reader. Like a cursor, it expires on
  /// an account change even if page one was already sliced successfully.
  RoomQuery _searchWindow(Future<List<Room>> Function() load,
      {int size=30,Duration timeout=const Duration(seconds:10)}) {
    final profile=_profileVersion;
    final source=_PublicSnapshot(this,load,timeout:timeout);
    List<Room>? snapshot;
    void checkProfile() {
      if (profile!=_profileVersion) {
        snapshot=null;
        throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
      }
    }
    return (page) async {
      checkProfile();
      if (page<1 || page>10000) return _noHits;
      final rows=snapshot??=await source.read();
      checkProfile();
      final start=(page-1)*size;
      return (rooms:rows.skip(start).take(size).toList(),more:start+size<rows.length);
    };
  }

  final _visits=<String,RoomQuery>{};
  int? _directoryProfile;
  Future<List<Room>> _directoryRooms(String? area,int page) async {
    if (page<1) return const [];
    final profile=_profileVersion;
    if (_directoryProfile!=profile) {
      _visits.clear();
      _directoryProfile=profile;
    }
    final key=area??'';
    if (page==1) {
      _visits.remove(key);
      if (_visits.length>=24) _visits.remove(_visits.keys.first);
      _visits[key]=openDirectory(area:area);
    }
    final reader=_visits[key];
    if (reader==null) return const [];
    final batch=await reader(page);
    if (_profileVersion!=profile) throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
    return identical(reader,_visits[key])?batch.rooms:const [];
  }
}

bool _searchWords(String value,{int limit=100}) =>
    value.isNotEmpty && value.length<=limit &&
    !RegExp(r'[\x00-\x1f\x7f]').hasMatch(value) &&
    !SharedText.searchAddress(value);

String _searchCut(String text,int limit) {
  if (text.length<=limit) return text;
  final last=text.codeUnitAt(limit-1);
  return text.substring(0,last>=0xd800 && last<=0xdbff?limit-1:limit).trimRight();
}

bool _containsQuery(Room room,String lower,{bool owner=false,bool group=false}) =>
    room.name.toLowerCase().contains(lower) || room.title.toLowerCase().contains(lower) ||
    room.id.value.toLowerCase().contains(lower) || owner && room.userId.toLowerCase().contains(lower) ||
    group && room.group.toLowerCase().contains(lower);

/// LiveLookup owns one reader per submitted search. The legacy Source entry
/// still accepts a page number and must not consume the home page's cursor.
mixin _PagedSearch on _DirectorySite implements PagedRoomSearch {
  final _legacyQueries=<String,RoomQuery>{};
  int? _searchProfile;

  @override
  Future<List<Room>> search(String text,int page) async {
    if (page<1 || page>10000) return const [];
    final profile=_profileVersion;
    if (_searchProfile!=profile) {
      _legacyQueries.clear();
      _searchProfile=profile;
    }
    // Numbered searches can interleave between a picker and a directory.
    // Do not reuse a cursor for a different keyword, even during a retry.
    final previous=_legacyQueries.remove(text);
    final read=page==1 || previous==null?openRoomSearch(text):previous;
    if (_legacyQueries.length>=8) _legacyQueries.remove(_legacyQueries.keys.first);
    _legacyQueries[text]=read;
    final result=await read(page);
    if (_profileVersion!=profile) throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
    return identical(_legacyQueries[text],read)?result.rooms:const [];
  }
}

/// Share one bounded in-flight catalogue request. A timeout, failed refresh
/// or late response must not replace a good snapshot.
final class _PublicSnapshot {
  _PublicSnapshot(this._site,this._load,{
    this.lifetime=const Duration(seconds:30),this.timeout=const Duration(seconds:10),
  });
  final _DirectorySite _site;
  final Future<List<Room>> Function() _load;
  final Duration lifetime,timeout;
  List<Room> _rows=const [];
  final _watch=Stopwatch();
  Future<List<Room>>? _pending;
  int? _profile;

  Future<List<Room>> read({bool fresh=false}) {
    final profile=_site._profileVersion;
    if (_profile!=profile) {
      _profile=profile;
      _rows=const [];
      _watch..stop()..reset();
      _pending=null;
    }
    if (!fresh && _watch.isRunning && _watch.elapsed<lifetime) return Future.value(_rows);
    final pending=_pending;
    if (pending!=null) return pending;
    late final Future<List<Room>> flight;
    flight=Future<List<Room>>.sync(_load).timeout(timeout).then((rows) {
      if (_site._profileVersion!=profile || !identical(_pending,flight)) {
        throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
      }
      _rows=List<Room>.unmodifiable(rows);
      _watch..reset()..start();
      return _rows;
    }).whenComplete(() {
      // A request that began before an account change cannot clear a new one.
      if (identical(_pending,flight)) _pending=null;
    });
    return _pending=flight;
  }
}
