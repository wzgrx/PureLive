import 'dart:async';
import 'dart:convert' show jsonEncode;

import 'package:astra_contracts/astra_contracts.dart';
import '../astra_application.dart' show Catalog, Stage, WatchSession;

final class QueuePreview {
  QueuePreview(this.rooms,this.existing,this.repeated,this.unsupported);
  final List<Room> rooms;
  final int existing,repeated,unsupported;
  int get excess=>(existing+rooms.length-RoomQueue.limit).clamp(0,1000000).toInt();
  String get summary=>[
    '新增 '+rooms.length.toString()+' 间',
    if(repeated>0) '已跳过 '+repeated.toString()+' 个重复房间',
    if(unsupported>0) '不支持 '+unsupported.toString()+' 间',
  ].join(' · ');
}

class RoomQueue {
  RoomQueue(this.library);
  final Library library;
  static const key = 'savedRoomQueue';
  static const limit=100;
  Object? _version;
  List<Room> _previous=const [];

  List<Room> read() {
    final raw = _version=library.preference(key);
    final result = <RoomId,Room>{};
    if(raw is List) {
      // Read pre-limit queues in full. They can be reordered or reduced.
      for(final item in raw.whereType<Json>().take(10000)) {
        try {
          final room=Room.read(item);
          if(eligible(room)) result.putIfAbsent(room.id,()=>room);
        } on FormatException { continue; }
      }
    }
    _previous=result.values.toList(growable:false);
    return List.of(_previous);
  }

  // A live channel may temporarily be looping a rerun. It is still a
  // monitorable channel but only a verified live reply can interrupt.
  static bool channel(Room room) =>
      !const {'direct','file','iptv','replay'}.contains(room.id.source) &&
      room.id.value.length <= 128 && !room.id.value.contains('://') &&
      !room.id.value.contains('?');
  static bool eligible(Room room) => channel(room) && room.status!=Broadcast.replay;

  /// Explicit groups may contain unchecked rooms. The follow fallback
  /// only accepts a confirmed live room, even if the anchor went offline.
  Room? adjacentLive(Room current,{required bool forward,List<Room>? group}) {
    final chat=current.chatRoom;
    bool same(Room r)=>r.id==current.id || r.chatRoom==chat;
    bool accept(Room r)=>!same(r) && eligible(r) && !r.finitePlayback &&
        r.listingNotice==null && r.status!=Broadcast.offline &&
        (group!=null || r.status==Broadcast.live);
    final db=library;
    // A different saved ID may resolve to the same chat. Preserve the
    // first matching row as anchor on sources that support aliases.
    final byChat=current.id.source=='xiaohongshu' || current.id!=chat;
    if (group==null && !byChat && db is FollowCursor &&
        !const {'bilibili','douyu','showroom'}.contains(current.id.source)) {
      return (db as FollowCursor).findAdjacentFollow(current.id,forward:forward,liveOnly:true,accept:accept);
    }
    final items=group ?? (byChat?db.favorites:db.liveFavorites(anchor:current.id));
    final at=items.indexWhere(same);
    if (at<0 && group!=null) return null;
    for (var offset=1;offset<=items.length;offset++) {
      final pos=at<0?(forward?offset-1:items.length-offset):
          (at+(forward?offset:-offset))%items.length;
      if (accept(items[pos])) return items[pos];
    }
    return null;
  }

  /// Previous/next from the remote includes offline subscriptions. The
  /// selected row can be absent or have changed to a replay since opening.
  Room? adjacentFollow(RoomId current,{required bool forward}) {
    final db=library;
    if (db is FollowCursor) {
      return (db as FollowCursor).findAdjacentFollow(current,forward:forward,liveOnly:false,accept:eligible);
    }
    final pool=library.favorites.where(eligible).toList();
    if (pool.isEmpty || pool.length==1 && pool.single.id==current) return null;
    final at=pool.indexWhere((room)=>room.id==current);
    return pool[at<0?(forward?0:pool.length-1):(at+(forward?1:-1))%pool.length];
  }

  QueuePreview preview(Iterable<Room> candidates) {
    final current=read();
    final known=current.map((r)=>r.id).toSet();
    final additions=<Room>[];
    int repeated=0,unsupported=0;
    for(final room in candidates) {
      if(!eligible(room) || room.lookupHint || !RelatedChange.supports(room.id)) { unsupported++; continue; }
      if(!known.add(room.id)) { repeated++;continue; }
      additions.add(room);
    }
    return QueuePreview(List.unmodifiable(additions),current.length,repeated,unsupported);
  }

  void replace(Iterable<Room> candidates) {
    final seen=<RoomId>{};
    final rooms=candidates.where((r)=>eligible(r) && seen.add(r.id)).toList();
    final before=_previous.map((r)=>r.id).toSet();
    if(rooms.length>limit && seen.any((id)=>!before.contains(id))) {
      throw FormatException('轮播列表上限为 100 间，请减少 '+(rooms.length-limit).toString()+' 间');
    }
    final encoded=<Json>[for(final room in rooms) {
      'platform':room.id.source,'roomId':room.id.value,
      'nick':room.name,'title':room.title,
      if(room.userId.isNotEmpty) 'userId':room.userId,
    }];
    final store=library;
    if(store is QueueWriter) {
      (store as QueueWriter).saveQueue(encoded,expected:_version);
    } else {
      store.setPreference(key,encoded);
    }
    _previous=rooms;
    _version=encoded;
  }

  /// A selection can outlive a reorder, another removal or an append in a
  /// second window. Drop only selected identities from the latest version.
  int removeAll(Iterable<RoomId> selected) {
    final ids=selected.toSet();
    if (ids.isEmpty) return 0;
    final latest=read();
    final before=latest.length;
    latest.removeWhere((room)=>ids.contains(room.id));
    final removed=before-latest.length;
    if (removed>0) replace(latest);
    return removed;
  }

  QueuePreview add(Iterable<Room> rooms) {
    final result=preview(rooms);
    if(result.rooms.isNotEmpty) replace([..._previous,...result.rooms]);
    return result;
  }
}

enum FallbackMode { queue, history, popular, category }

/// A source is a reference, never a cached room list or a playback URL.
/// History and the queue are read at the time the corresponding step starts.
final class FallbackTarget {
  const FallbackTarget._(this.mode,{this.platform='',this.name='',this.address,this.legacyGameId=''});
  static const queue=FallbackTarget._(FallbackMode.queue);
  static const history=FallbackTarget._(FallbackMode.history);
  final FallbackMode mode;
  final String platform,name,legacyGameId;
  final DirectoryArea? address;
  String get area=>address?.code??'';
  String get areaType=>address?.type??'';

  static FallbackTarget? parse(Json value,{TwitchAreaIndex? games}) {
    final mode=value['mode'];
    if (mode=='queue') return queue;
    if (mode=='history') return history;
    final source=value['platform'];
    if (source is! String || !RegExp(r'^[a-z0-9_-]{1,48}$').hasMatch(source) ||
        const {'iptv','direct','file','replay'}.contains(source)) return null;
    if (mode=='popular') return FallbackTarget._(FallbackMode.popular,platform:source);
    final saved=value['area'];
    if (mode!='category' || saved is! Json || saved['platform']!=source) return null;
    final ref=source=='twitch' && games!=null?games.enrich(saved):saved;
    final id=ref['areaId'],type=ref['areaType']??'',label=ref['areaName'];
    if ((id is! String && !(source=='twitch' && id is int)) || type is! String) return null;
    final category=DirectoryArea.stored(source,ref);
    // An external special must never be started by unattended rotation.
    if (!category.valid || category.officialPage!=null) return null;
    final name=label is String && label.length<=150 && !label.contains('://') &&
        !RegExp(r'[\x00-\x1f]').hasMatch(label) ? label.trim() : '';
    return FallbackTarget._(FallbackMode.category,platform:source,address:category,
        name:name.isEmpty?category.code:name,legacyGameId:source=='twitch'?DirectoryArea.twitchNumber(ref):'');
  }

  FallbackTarget withReference(DirectoryArea? other) {
    final current=address;
    if(current==null || other==null || other.youtubeReference.isEmpty ||
        current.key!=other.key || current.youtubeReference.isNotEmpty) return this;
    return FallbackTarget._(mode,platform:platform,name:name,address:other,legacyGameId:legacyGameId);
  }

  String get key=>[mode.name,platform,if (const {'tiktok','missevan','chzzk','acfun'}.contains(platform)) areaType,area].join(':');

  Json get data=>{
    'mode':mode.name,
    if (platform.isNotEmpty) 'platform':platform,
    if (mode==FallbackMode.category) 'area':{
      'platform':platform,'areaId':legacyGameId.isEmpty?address!.backupCode:legacyGameId,'areaName':name,
      if (platform=='twitch') 'shortName':area==legacyGameId?'':area,
      if (address!.backupType.isNotEmpty) 'areaType':address!.backupType,
    },
  };
}

abstract final class AutoFallback {
  static const key='autoSwitchFallback';
  static List<FallbackTarget> read(Library store)=>_read(store,store.preference(key));

  static List<FallbackTarget> _read(Library store,Object? raw) {
    final items=_decode(raw);
    if (!items.any((v)=>v.mode==FallbackMode.category &&
        (v.platform=='youtube' && v.address?.youtubeReference=='' ||
         v.platform=='twitch' && (v.legacyGameId.isEmpty || v.legacyGameId==v.area)))) return items;
    final saved=store.preference('savedAreas');
    if (saved is! List) return items;
    final known=<String,DirectoryArea>{};
    final rows=saved.take(2048).whereType<Json>();
    for (final row in rows) {
      if (row['source']!='youtube') continue;
      final area=DirectoryArea.stored('youtube',row);
      if (area.valid && area.youtubeReference.isNotEmpty) known[area.key]=area;
    }
    final games=TwitchAreaIndex([
      ...rows,
      for (final item in items)
        if (item.mode==FallbackMode.category && item.platform=='twitch') item.data['area'] as Json,
    ]);
    final resolved=<String,FallbackTarget>{};
    for (final item in items) {
      final enriched=item.platform=='twitch' && item.address!=null
          ?FallbackTarget.parse(item.data,games:games)??item
          :item.withReference(known[item.address?.key]);
      resolved.putIfAbsent(enriched.key,()=>enriched);
    }
    return resolved.values.toList(growable:false);
  }

  /// An older secondary source may be the only copy of a bookmark. Repair
  /// only its routing fields, preserving the original order, unknown entries
  /// and the single-target fields read by earlier clients.
  static void learnDirectory(Library store,String site,AreaLabels labels) {
    if (site!='twitch' && site!='youtube') return;
    final raw=store.preference(key);
    if (raw is! Json || raw['mode']=='stop') return;
    final steps=raw['sources'];
    if (steps is List && steps.length>2048) return;
    final targets=<Json>[raw,if (steps is List) ...steps.whereType<Json>()];
    if (!targets.any((v)=>v['mode']=='category' && v['platform']==site)) return;
    final saved=store.preference('savedAreas');
    final games=site=='twitch'?TwitchAreaIndex.directory(labels,[
      if (saved is List) ...saved.take(2048).whereType<Json>(),
      for (final v in targets)
        if (v['mode']=='category' && v['platform']==site && v['area'] is Json)
          v['area'] as Json,
    ]):null;
    Json enrich(Json item) {
      final row=item['area'];
      if (item['mode']!='category' || item['platform']!=site ||
          row is! Json || row['platform']!=site) return item;
      final area=DirectoryArea.stored(site,row);
      if (!area.valid) return item;
      if (games!=null) {
        final updated=games.enrich(row);
        if (identical(row,updated)) return item;
        final number=DirectoryArea.twitchNumber(updated);
        final address=DirectoryArea.stored(site,updated);
        if (number.isEmpty || address.code==number || labels.gameIds[address.code]!=number) return item;
        return {...item,'area':{...row,'areaId':number,'shortName':address.code}};
      }
      if (area.youtubeReference.isNotEmpty || !labels.containsKey(area.code)) return item;
      final address=area.withYoutubeReference(labels.references[area.code]);
      if (address.youtubeReference.isEmpty) return item;
      return {...item,'area':{...row,'areaId':address.backupCode,'areaType':address.backupType}};
    }
    var next=enrich(raw);
    if (steps is List) {
      List<Object?>? entries;
      for (var i=0;i<steps.length;i++) {
        final entry=steps[i];
        if (entry is! Json) continue;
        final changed=enrich(entry);
        if (identical(entry,changed)) continue;
        entries??=List<Object?>.of(steps);
        entries[i]=changed;
      }
      if (entries!=null) next={...next,'sources':entries};
    }
    if (!identical(raw,next)) replacePreferenceGroup(store,{key:raw},{key:next});
  }

  static List<FallbackTarget> _decode(Object? rawValue) {
    final value=preferenceRules[key]!.normalize(rawValue) as Json;
    if (value['mode']=='stop') return const [];
    final raw=value.containsKey('sources')?value['sources']:[value];
    if (raw is! List) return const [];
    final found=<String,FallbackTarget>{};
    final records=raw.take(2048).whereType<Json>();
    final games=TwitchAreaIndex(records.where((row)=>row['mode']=='category' &&
        row['platform']=='twitch' && FallbackTarget.parse(row)!=null)
        .map((row)=>row['area'] as Json));
    for (final row in records) {
      final item=FallbackTarget.parse(row,games:games);
      if (item!=null) found[item.key]=found[item.key]?.withReference(item.address)??item;
    }
    return found.values.toList(growable:false);
  }

  /// Resolve only relationships that an existing entry can prove. Keep
  /// all positions, including duplicates, so the editor can still detect an
  /// actual reorder and ask the user to reopen a conflicting draft.
  static List<FallbackTarget> enrichTargets(List<FallbackTarget> items,Iterable<FallbackTarget> known) {
    final addresses=<String,DirectoryArea>{};
    final games=<Json>[];
    for (final item in [...known,...items]) {
      final area=item.address;
      if (area==null) continue;
      if (area.youtubeReference.isNotEmpty) addresses[item.key]=area;
      if (item.platform=='twitch') games.add(item.data['area'] as Json);
    }
    final index=TwitchAreaIndex(games);
    return [for (final item in items)
      if (item.platform=='twitch' && item.address!=null)
        FallbackTarget.parse(item.data,games:index)??item
      else
        item.withReference(addresses[item.key])];
  }

  static String order(Iterable<FallbackTarget> items)=>items.map((e)=>e.key).join('|');

  static void save(Library store,List<FallbackTarget> items,{required String expected,
      List<FallbackTarget>? basedOn}) {
    final raw=store.preference(key);
    final existing=_read(store,raw);
    if (order(existing)!=expected && (basedOn==null || order(basedOn)!=expected ||
        order(enrichTargets(basedOn,existing))!=order(existing))) {
      throw const Failure(Problem.cancelled,'备用来源已在别处更新，请重新打开设置');
    }
    final resolved=enrichTargets(items,existing);
    if (resolved.length>2048 || resolved.map((e)=>e.key).toSet().length!=resolved.length) {
      throw const Failure(Problem.malformed,'备用来源过多或有重复项');
    }
    // Reordering an older view must not discard an address recovered in
    // another window while the ordered set of keys stayed unchanged.
    final entries=[for(final item in resolved) item.data];
    // Earlier clients read the first entry. No selection still means stop.
    final updated=<String,Object?>{
      if (entries.isEmpty) 'mode':'stop' else ...entries.first,
      if (entries.length>1) 'sources':entries,
    };
    if (!replacePreferenceGroup(store,{key:raw},{key:updated})) {
      throw const Failure(Problem.cancelled,'备用来源已更新，请重新打开设置');
    }
  }
}

/// A page belongs to a single playback session. Freeze its filtered order once
/// so later pagination, history writes and settings edits cannot change scope.
final class PageChannels extends Iterable<Room> {
  factory PageChannels(Iterable<Room> rows,{required bool timed,required bool shuffled}) {
    final ids=<RoomId>{},chats=<RoomId>{};
    final list=[for(final row in rows)
      if (playable(row) && ids.add(row.id) && chats.add(row.chatRoom)) row];
    if(shuffled) list.shuffle();
    return PageChannels._(List.unmodifiable(list),timed,shuffled);
  }

  PageChannels._(this.rooms,this.timed,this.shuffled);
  final List<Room> rooms;
  final bool timed,shuffled;
  @override Iterator<Room> get iterator=>rooms.iterator;
  @override int get length=>rooms.length;

  static bool playable(Room row)=>RoomQueue.eligible(row) && !row.finitePlayback &&
      row.status!=Broadcast.offline && row.listingNotice==null && !row.lookupHint;
  bool includes(Room row)=>rooms.any((r)=>r.id==row.id || r.chatRoom==row.chatRoom);
}

/// Owns a single cell, not a decoder. The caller retains the controller when
/// an automatic switch creates the next player and resets it for manual choices.
final class AutoAdvance {
  AutoAdvance(this.catalog,this.library,{
    required this.canMove,required this.replace,required this.occupied,
    required this.exhausted,this.allowed,
  });
  final Catalog catalog;
  final Library library;
  final bool Function() canMove;
  final bool Function(Room) occupied;
  final void Function(Room) replace;
  final void Function() exhausted;
  final _seen = <RoomId>{};
  final _changedInterfaces=<String,Set<RoomId>>{};
  Timer? _wait, _healthy;
  WatchSession? _current;
  int _epoch = 0, _refresh = 0;
  bool _closed = false, _checking = false, _done = false;
  bool _awaitingView=false;
  final bool Function()? allowed;
  PageChannels? _page;
  PageChannels? get page=>_page;
  void usePage(PageChannels? source) {
    if(identical(source,_page)) return;
    if(source!=null && (source.timed || source.length<2)) throw ArgumentError('Invalid switch page');
    reset();
    _page=source;
  }
  bool get enabled=>allowed?.call()??(_page!=null || library.preference('autoSwitchLiveFollows')==true);
  // An interrupted or cancelled request need not exhaust every candidate.
  // Only a live retry/search retains priority over a scheduled wall turn.
  bool get handlingFailure=>!_closed && !_done &&
      (_checking || _wait?.isActive==true);

  // Subscribe only after normal recovery has run out. A stopped round
  // waits for a real change to the available candidates, never a poll.
  StreamSubscription<SwitchUpdate>? _inputs;
  final _changedFollows=<RoomId>{};
  bool _reloadFollows=false;
  int? _externalVersion;
  Timer? _afterRefresh;
  Map<RoomId,String> _online={};
  Set<RoomId> _queued={};
  final _newCandidates=<RoomId>{};
  final _removedDuringCheck=<RoomId>{};
  final _probed=<RoomId>{};
  bool _policyChanged=false,_onlyNew=false,_usesQueue=false;
  String _policy='';

  Map<RoomId,String> _liveFollows(Iterable<Room> follows)=><RoomId,String>{
    for (final room in follows)
      if (room.status==Broadcast.live && room.listingNotice==null)
        room.id:room.liveOccurrence,
  };
  Set<RoomId> _queueKeys()=>RoomQueue(library).read().map((r)=>r.id).toSet();

  String _policyKey(List<FallbackTarget> steps,RoomOrdering prefs)=>jsonEncode([
    enabled,library.preference('autoSwitchCandidateLimit'),
    library.preference('autoSwitchProbeAllFollows')==true,
    for (final step in steps) [step.key,step.address?.route],
    prefs.special,prefs.primary.encode(),prefs.secondary.encode(),
  ]);

  void _monitorInputs(List<FallbackTarget> steps,RoomOrdering prefs,List<Room> follows,{required bool incremental}) {
    final store=library;
    if (store is! SwitchInputs) return;
    _policy=_policyKey(steps,prefs);
    _usesQueue=steps.any((e)=>e.mode==FallbackMode.queue);
    // A retry restricted to A must not acknowledge B's pending notification.
    // Its snapshot is only for ranking A, not the baseline of all follows.
    if (!incremental) {
      _online=_liveFollows(follows);
      _externalVersion=store is SwitchDeltas?(store as SwitchDeltas).externalFollowVersion:null;
    }
    _queued=_usesQueue?_queueKeys():<RoomId>{};
    if (_inputs!=null) return;
    final updates=store is SwitchDeltas?(store as SwitchDeltas).switchUpdates:
        (store as SwitchInputs).switchInputs.map<SwitchUpdate>((input)=>(input:input,rooms:null));
    _inputs=updates.listen(_inputChanged);
  }

  void _releaseInputs() {
    _afterRefresh?.cancel();
    _afterRefresh=null;
    unawaited(_inputs?.cancel());
    _inputs=null;
    _changedFollows.clear();
    _reloadFollows=false;
    _externalVersion=null;
    _online.clear();
    _queued.clear();
    _newCandidates.clear();
    _removedDuringCheck.clear();
    _policyChanged=_onlyNew=_usesQueue=false;
    _policy='';
  }

  void _inputChanged(SwitchUpdate event) {
    if (_closed || _inputs==null || _current?.stage!=Stage.failed) return;
    try {
      switch (event.input) {
        case SwitchInput.follows:
          final ids=event.rooms;
          if (ids==null) {
            _reloadFollows=true;
          } else if (!_reloadFollows) {
            _changedFollows.addAll(ids);
          }
          if (_afterRefresh?.isActive!=true) {
            _afterRefresh=Timer(const Duration(milliseconds:180),_updatedFollows);
          }
          return;
        case SwitchInput.queue:
          if (!_usesQueue) return;
          final now=_queueKeys();
          if (_checking) _removedDuringCheck.addAll(_queued.difference(now));
          _newCandidates.addAll(now.difference(_queued));
          _queued=now;
        case SwitchInput.preferences:
          final signature=_policyKey(AutoFallback.read(library),RoomOrdering.read(library));
          if (signature==_policy) return;
          _policy=signature;
          _policyChanged=true;
      }
      scheduleMicrotask(_wakeOnChange);
    } on Object {
      // The store may already be closing. Keep the stopped round intact.
    }
  }

  void _updatedFollows() {
    if (_closed || _inputs==null || _current?.stage!=Stage.failed) return;
    try {
      final store=library;
      final index=store is SwitchDeltas?store as SwitchDeltas:null;
      final version=index?.externalFollowVersion;
      final partial=index!=null && !_reloadFollows && version==_externalVersion;
      final current=_liveFollows(partial
          ?index.selectedFollows({for (final id in _changedFollows) id.key})
          :store.liveFavorites());
      for (final entry in current.entries) {
        final old=_online[entry.key];
        if (old==null || entry.value.isNotEmpty && old!=entry.value) {
          _newCandidates.add(entry.key);
        }
      }
      if (partial) {
        for (final id in _changedFollows) { _online.remove(id); }
        _online.addAll(current);
      } else {
        _online=current;
      }
      _externalVersion=version;
      _changedFollows.clear();
      _reloadFollows=false;
      _wakeOnChange();
    } on Object {
      // No new online evidence if the snapshot failed.
    }
  }

  void _wakeOnChange() {
    final owner=_current;
    if (_closed || owner==null || owner.stage!=Stage.failed ||
        !_done || _checking || !_policyChanged && _newCandidates.isEmpty) return;
    _onlyNew=!_policyChanged;
    _done=false;
    observe(owner);
  }

  static bool recoverable(WatchSession session) {
    final problem=session.problem;
    if (problem?.kind==Problem.malformed) {
      final room=session.room;
      // Only an already identified public live room can be affected by a
      // changed response shape. A bad pasted link is not a switch request.
      return room!=null && !room.lookupHint && !room.finitePlayback &&
          room.listingNotice==null && RoomQueue.eligible(room) &&
          problem?.unresolvedShare!=true && !const {401,403,429,451}.contains(problem?.httpStatus);
    }
    return const {Problem.transport,Problem.decoder,Problem.offline,Problem.unavailable}
        .contains(problem?.kind);
  }

  /// A playing wall cell can keep decoding the tail after the presenter
  /// stops. Reopen that room first. This counts as the first of the two
  /// confirmations, and a successful reopen never starts a candidate scan.
  void confirmOffline(WatchSession owner,Room expected,Room answer) {
    if (_closed || _checking || !identical(owner,_current) || !identical(owner.room,expected) ||
        owner.stage!=Stage.playing || owner.systemPausing || !enabled || !canMove() ||
        expected.status!=Broadcast.live || !RoomQueue.eligible(expected) ||
        expected.finitePlayback || expected.listingNotice!=null || expected.lookupHint ||
        answer.id!=expected.id || answer.status!=Broadcast.offline || answer.lookupHint ||
        answer.listingNotice!=null || expected.userId.isNotEmpty && answer.userId.isNotEmpty &&
        expected.userId!=answer.userId) return;
    _healthy?.cancel();
    _seen.add(expected.id);
    _refresh=1;
    unawaited(owner.retry());
  }

  void reset() {
    _releaseInputs();
    _epoch++;
    _wait?.cancel();
    _healthy?.cancel();
    _awaitingView=false;
    _seen.clear();
    _changedInterfaces.clear();
    _probed.clear();
    _checking = false;
    _done = false;
    _refresh = 0;
  }

  void dispose() {
    _closed = true;
    reset();
    _current = null;
  }

  void observe(WatchSession session) {
    if (_closed) return;
    if (_current != session) {
      _releaseInputs();
      _done=false;
      _epoch++;
      _wait?.cancel();
      _healthy?.cancel();
      _awaitingView=false;
      _current = session;
      _checking = false;
    }
    if (session.stage != Stage.failed) {
      _awaitingView=false;
      if (_checking) { _epoch++; _checking=false; }
    }
    if (session.stage == Stage.playing) {
      if (_inputs!=null) _releaseInputs();
      _done=false;
      _wait?.cancel();
      if (_seen.isNotEmpty && _healthy?.isActive != true) {
        _healthy = Timer(const Duration(seconds:30),reset);
      }
      return;
    }
    _healthy?.cancel();
    if (session.stage != Stage.failed) {
      _releaseInputs();
      _done=false;
      _wait?.cancel();
      return;
    }
    if (_awaitingView && canMove()) {
      _wait?.cancel();
      _awaitingView=false;
    }
    if (_done || _checking || _wait?.isActive == true || !enabled) return;
    final room = session.room;
    if (room == null || !RoomQueue.eligible(room)) return;
    if (!recoverable(session)) return;
    final turn = _epoch;
    final retryDelay=_refresh==1 && session.problem?.kind!=Problem.malformed?3:1;
    _wait = Timer(Duration(seconds:retryDelay),() {
      if (_closed || turn != _epoch || session.stage != Stage.failed || !enabled) return;
      if (!canMove()) {
        _waitForView(session,turn);
        return;
      }
      _seen.add(room.id);
      final malformed=session.problem?.kind==Problem.malformed;
      if (_refresh < (malformed?1:2)) {
        _refresh++;
        unawaited(session.retry());
        return;
      }
      // Confirm changed responses once; only this recovery round should
      // deprioritize the affected platform.
      if (malformed) (_changedInterfaces[room.id.source]??=<RoomId>{}).add(room.id);
      unawaited(_find(session,turn));
    });
  }

  void viewRestored() {
    final owner=_current;
    if (_awaitingView && owner!=null) observe(owner);
  }

  void _waitForView(WatchSession owner,int turn,{bool idle=false}) {
    if(_closed || _done || turn!=_epoch || owner!=_current ||
        owner.stage!=Stage.failed || !enabled) return;
    _wait?.cancel();
    // A modal route, a gesture or a temporary loss of focus may overlap the
    // retry. No polling of the platform until the same failed view is usable.
    _awaitingView=true;
    _wait=Timer.periodic(Duration(seconds:idle?10:2),(timer) {
      if(_closed || turn!=_epoch || owner!=_current || owner.stage!=Stage.failed || !enabled) {
        timer.cancel();
        return;
      }
      if(canMove()) {
        timer.cancel();
        observe(owner);
      } else if(!idle && timer.tick>=30) {
        _waitForView(owner,turn,idle:true);
      }
    });
  }

  Future<List<Room>> _secondary(FallbackTarget step) async {
    switch (step.mode) {
      case FallbackMode.queue:
        return RoomQueue(library).read();
      case FallbackMode.history:
        return library.history;
      case FallbackMode.popular:
      case FallbackMode.category:
        final site=catalog.all.where((s)=>s.id==step.platform).firstOrNull;
        if (site==null) return const [];
        if (step.mode==FallbackMode.popular && site.capabilities.contains(Capability.directory)) {
          return site.browse(page:1);
        }
        if (step.mode==FallbackMode.category && site is AreaSource) {
          if (step.platform=='twitch' && step.legacyGameId==step.area) return const [];
          return site.area(step.address!.route,1);
        }
        return const [];
    }
  }

  bool _stillListed(FallbackTarget? step,RoomId id) => switch (step?.mode) {
    null=>library.follows(id),
    FallbackMode.queue=>RoomQueue(library).read().any((r)=>r.id==id),
    FallbackMode.history=>library.history.any((r)=>r.id==id),
    _=>id.source==step?.platform,
  };

  Future<void> _find(WatchSession owner,int turn) async {
    _checking=true;
    final additions=_onlyNew && !_policyChanged?Set<RoomId>.of(_newCandidates):null;
    _seen.removeAll(_newCandidates);
    if (_policyChanged) _probed.clear();
    _probed.removeAll(_newCandidates);
    _removedDuringCheck.clear();
    _newCandidates.clear();
    _policyChanged=_onlyNew=false;
    // A modal can disappear between a provider returning and the stream
    // closing. Keep that interruption visible to the end of this attempt.
    var interrupted=false;
    RoomId? inDelivery;
    // A profile can change between returning a status and delivering the
    // stream event, or while a fallback directory is loading. Restart only
    // an already active round, retaining probes from unaffected sources.
    final revisions=<String,int?>{};
    void remember(String site) {
      if(site.isNotEmpty) revisions.putIfAbsent(site,()=>catalog.profileRevision?.call(site));
    }
    bool changedProfile() {
      if(_closed || _epoch!=turn || _current!=owner || owner.stage!=Stage.failed) return false;
      final changed={for(final e in revisions.entries)
        if(e.value!=catalog.profileRevision?.call(e.key)) e.key};
      if(changed.isEmpty) return false;
      _probed.removeWhere((id)=>changed.contains(id.source));
      _changedInterfaces.removeWhere((site,_)=>changed.contains(site));
      interrupted=true;
      return true;
    }
    bool valid() {
      if (_closed || _epoch!=turn || owner!=_current ||
          owner.stage!=Stage.failed || !enabled || interrupted) return false;
      if (!canMove()) interrupted=true;
      return !interrupted;
    }
    try {
      final maximum=preferenceRules['autoSwitchCandidateLimit']!.normalize(
          library.preference('autoSwitchCandidateLimit')) as int;
      final page=_page;
      final probeAll=page!=null || library.preference('autoSwitchProbeAllFollows')==true;
      final steps=page==null?AutoFallback.read(library):const <FallbackTarget>[];
      final order=AutoFallback.order(steps);
      final failedSites=<String>{
        for (final entry in _changedInterfaces.entries) if (entry.value.length>=2) entry.key,
      };
      final checked=<RoomId>{};
      final prefs=RoomOrdering.read(library);
      final anchor=owner.room?.id;
      List<Room> candidatesForVisit() {
        if(page!=null) return page.rooms;
        final store=library;
        if (additions==null || store is! FollowSubset) {
          return probeAll?store.favorites:store.liveFavorites(anchor:anchor);
        }
        // Retain the anchor for wraparound ordering, including when offline.
        final selected=(store as FollowSubset).selectedFollows({
          if (anchor!=null) anchor.key,for (final id in additions) id.key,
        });
        return [for (final r in selected)
          if (probeAll || r.id==anchor || r.status==Broadcast.live) r];
      }
      final follows=candidatesForVisit();
      if(page==null) _monitorInputs(steps,prefs,follows,incremental:additions!=null);
      // A slow secondary lookup can finish before a batched follow update
      // reaches the listener. Compare against the original snapshot, not
      // untried entries past the primary budget.
      bool newPrimary(Room winner) {
        if (additions!=null) return false;
        final prior=_liveFollows(follows);
        var changed=false;
        for (final room in library.liveFavorites()) {
          if (room.id==winner.id || room.status!=Broadcast.live || room.listingNotice!=null ||
              !RoomQueue.channel(room) || occupied(room) || failedSites.contains(room.id.source) ||
              !catalog.statusChecks.supports(room)) continue;
          final old=prior[room.id];
          if (old!=null && (room.liveOccurrence.isEmpty || room.liveOccurrence==old)) continue;
          _newCandidates.add(room.id);
          changed=true;
        }
        return changed;
      }
      // Compare only switching rules. A sort change on an unrelated shelf
      // must not start a second round of platform reads.
      String priorities(RoomOrdering rules)=>jsonEncode([
        rules.special,rules.primary.encode(),rules.secondary.encode(),
      ]);
      final ranking=priorities(prefs);
      bool stillCurrent() {
        if (!valid()) return false;
        final sameLimit=maximum==preferenceRules['autoSwitchCandidateLimit']!.normalize(library.preference('autoSwitchCandidateLimit'));
        if (sameLimit && (page!=null || !_policyChanged && order==AutoFallback.order(AutoFallback.read(library)) &&
            probeAll==(library.preference('autoSwitchProbeAllFollows')==true) &&
            ranking==priorities(RoomOrdering.read(library)))) return true;
        // A return from settings may race with an older directory response.
        _epoch++;
        _checking=false;
        _policyChanged=true;
        observe(owner);
        return false;
      }

      // Each layer has its own budget. A setting of zero scans the available
      // collection or one directory page, never an unbounded sequence of pages.
      for (final step in <FallbackTarget?>[null,...steps]) {
        if (!stillCurrent()) return;
        final secondary=step!=null;
        // A new follow or re-added queue member permits only that candidate.
        // Never reopen unrelated recommendation feeds on a library signal.
        if (additions!=null && step!=null && step.mode!=FallbackMode.queue) continue;
        if (step!=null && failedSites.contains(step.platform)) continue;
        if (step!=null) remember(step.platform);
        List<Room> pool;
        try {
          pool=step==null?follows:
              await _secondary(step).timeout(
              // The isolated TikTok directory has its own 28-second
              // deadline. A short generic timer used to discard a valid
              // page while its visitor document was still loading.
              step.platform=='tiktok' && (step.mode==FallbackMode.popular ||
                  step.mode==FallbackMode.category)
                  ?const Duration(seconds:32):const Duration(seconds:12));
        } on Failure catch (error) {
          if(changedProfile()) return;
          if (error.kind==Problem.cancelled) {
            if(valid()) _done=true;
            return;
          }
          if (step!=null && (error.kind==Problem.throttled || error.kind==Problem.login)) {
            failedSites.add(step.platform);
          }
          continue;
        } on Exception {
          continue;
        }
        if (changedProfile() || !stillCurrent()) return;
        if (step?.mode==FallbackMode.popular || step?.mode==FallbackMode.category) {
          // Even if the provider ignores page size, sample at most one
          // bounded page. Priorities apply after shuffling equal-rank rooms.
          final limit=maximum==0 || !prefs.secondary.empty?100:maximum.clamp(1,100);
          pool=pool.take(limit).toList()..shuffle();
        }
        final preference=secondary?prefs.secondary:prefs.primary;
        List<Room> rank(List<Room> rows) {
          final position=secondary?-1:rows.indexWhere((r)=>r.id==anchor ||
              page!=null && r.chatRoom==owner.room?.chatRoom);
          final cycle=[for (int i=1;i<=rows.length;i++) rows[(position+i)%rows.length]];
          if(page!=null) return cycle;
          final ordered=preference.prioritize(cycle,library,prefs.special);
          if (_changedInterfaces.isEmpty) return ordered;
          // Preserve the selected priority inside both sets and reapply the
          // same partition when validating the winning row after the await.
          return [
            for (final row in ordered) if (!_changedInterfaces.containsKey(row.id.source)) row,
            for (final row in ordered) if (_changedInterfaces.containsKey(row.id.source)) row,
          ];
        }
        bool eligible(Room candidate,{RoomId? reconsider}) {
          if (step?.mode==FallbackMode.queue && _removedDuringCheck.contains(candidate.id)) return false;
          if (candidate.id!=reconsider && _probed.contains(candidate.id) ||
              additions!=null && !additions.contains(candidate.id)) return false;
          if (!RoomQueue.channel(candidate) || _seen.contains(candidate.id) || occupied(candidate) ||
              failedSites.contains(candidate.id.source) || secondary && candidate.listingNotice!=null ||
              !secondary && !probeAll && candidate.status!=Broadcast.live) return false;
          if (step!=null && step.platform.isNotEmpty && candidate.id.source!=step.platform) return false;
          return catalog.statusChecks.supports(candidate);
        }
        // Pull replacements only when an earlier platform stops answering.
        // Never assign the whole layer's budget to unissued checks.
        Iterable<Room> candidates() sync* {
          for (final candidate in rank(pool)) {
            if (!eligible(candidate) || !checked.add(candidate.id)) continue;
            remember(candidate.id.source);
            yield candidate;
          }
        }
        // Follow membership is indexed. Queue and history require loading
        // the collection, so re-read those only for a verified live result.
        bool wanted(Room room)=>!occupied(room) && (page!=null || step!=null || library.follows(room.id)) &&
            (step?.mode!=FallbackMode.queue || !_removedDuringCheck.contains(room.id));
        await for(final fresh in catalog.statusChecks.ranked(candidates(),maximum:maximum,
            hasAlternative:(site)=>pool.any((r)=>r.id.source!=site && !checked.contains(r.id) && eligible(r)),
            current:valid,wanted:wanted,blocked:failedSites,checked:(id) {
              if (turn==_epoch) _probed.add(id);
            })) {
          inDelivery=fresh.id;
          if(changedProfile() || !valid()) return;
          inDelivery=null;
          if(fresh.status!=Broadcast.live || fresh.listingNotice!=null || !wanted(fresh) ||
              (page==null?!_stillListed(step,fresh.id):!PageChannels.playable(fresh) || !page.includes(fresh))) continue;
          // Retain actual probes across immediate failures of the next
          // player. A changed priority or a newly live room releases them.
          if(!stillCurrent()) return;
          // Tags attached to rooms and the order of a local list can change
          // without changing the ranking settings. Recheck the winner before
          // committing. Reuse the same random sample for directory sources.
          final latest=switch (step?.mode) {
            null=>candidatesForVisit(),
            FallbackMode.queue=>RoomQueue(library).read(),
            FallbackMode.history=>library.history,
            _=>pool,
          };
          final winner=rank(latest).where((r)=>eligible(r,reconsider:fresh.id)).firstOrNull;
          if (winner?.id!=fresh.id || secondary && newPrimary(fresh)) {
            _probed.remove(fresh.id);
            if (additions!=null) {
              _onlyNew=true;
              _newCandidates.addAll(additions.where((id)=>!_probed.contains(id)));
            }
            _epoch++;
            _checking=false;
            observe(owner);
            return;
          }
          _seen.add(fresh.id);
          _refresh=0;
          _checking=false;
          _releaseInputs();
          replace(fresh);
          return;
        }
      }
      if (!changedProfile() && stillCurrent()) {
        _done=true;
        if (additions==null && !_policyChanged && _newCandidates.isEmpty) exhausted();
      }
    } on Failure catch (error) {
      if(!changedProfile() && valid()) {
        _done=true;
        if(error.kind!=Problem.cancelled) exhausted();
      }
    } catch (_) {
      if (valid()) { _done=true;exhausted(); }
    } finally {
      if (_epoch==turn) {
        _checking=false;
        if (_done) _wakeOnChange();
        if(!_closed && !_done && owner==_current && owner.stage==Stage.failed &&
            (interrupted || !canMove())) {
          if (inDelivery!=null) _probed.remove(inDelivery);
          if (additions!=null && !_policyChanged) {
            _onlyNew=true;
            _newCandidates.addAll(additions.where((id)=>!_probed.contains(id)));
          }
          if (canMove()) {
            observe(owner);
          } else {
            _waitForView(owner,turn);
          }
        }
      }
    }
  }
}
