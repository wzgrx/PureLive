part of 'astra_adapters.dart';

typedef NoteDifference = ({
  Room room, String local, int localAt, String incoming, int incomingAt,
});

/// One connected component, including all local groups touched by a set of
/// incoming groups. Selecting it must never split another component.
final class AssociationProposal {
  AssociationProposal._(this._groups, this.existing, this.additions);
  final List<String> _groups;
  final List<List<Room>> existing;
  final List<Room> additions;
  int get count => existing.fold(additions.length,(n,group)=>n+group.length);
  bool get exceedsLimit => count>RelatedChange.limit;
  List<Room> get _members => [for(final rows in existing) ...rows,...additions];
}

// A room card and its journal form one identity decision. Applying a
// journal alone would also change the date shown by recentVisits().
final class _HistoryRestore {
  _HistoryRestore(this.existing,this.additions,this.conflicts);
  final Map<String,int?> existing;
  final List<Room> additions;
  final Set<String> conflicts;
}

/// What a merge will insert without asking about a conflict. A deletion in
/// another window must not turn a retained note or a declined link into an
/// automatic insertion. Unrelated edits and the total row count may change.
final class _DetailAdditions {
  _DetailAdditions(this.noteKeys,this.localNotes,this.groups);
  final Set<String> noteKeys;
  final int localNotes;
  final List<AssociationProposal> groups;

  bool matches(_DetailAdditions before) {
    if (noteKeys.length!=before.noteKeys.length || !noteKeys.containsAll(before.noteKeys) ||
        groups.length!=before.groups.length) return false;
    for (final (index,group) in groups.indexed) {
      final prior=before.groups[index].additions;
      if (group.additions.length!=prior.length) return false;
      for (final (i,room) in group.additions.indexed) {
        if (room.id!=prior[i].id) return false;
      }
    }
    return true;
  }
}

final class TransferReview {
  TransferReview._(this._signature,this._snapshotAtPreview,this.notes,this.associations,this._additions,
      this._history,this._observations,this._interactions,this.historyLimit,this._favorites,this._retainedTags,this.previouslyImported,
      this._followMatches,this.sameIdConflicts,this._tagMatches,this._alertMatches,
      this.keepsAlertScope,this.alertImpact);

  final int sameIdConflicts;
  final Map<String,String?> _alertMatches;
  bool get hasAlertConflicts=>_alertMatches.containsValue(null);
  // A null target means several local hosts claim a
  // broadcast, or the host information disagrees. Never move a label there.
  final Map<String,String?> _followMatches;
  int get matchedFollows=>_followMatches.values.whereType<String>().length;
  int get ambiguousFollows=>_followMatches.length-matchedFollows;
  // Tag-only restores must neither inflate the follow counts nor lose a
  // verified alias when the corresponding follow section is deselected.
  final Map<String,String?> _tagMatches;
  bool get hasTagConflicts=>_tagMatches.containsValue(null);
  final String _signature, _snapshotAtPreview;
  final List<NoteDifference> notes;
  final List<AssociationProposal> associations;
  final _DetailAdditions _additions;
  final _HistoryRestore _history;
  final _InteractionMerge _interactions;
  int get addedInteractions=>_interactions.accepted.length;
  int get displacedInteractions=>_interactions.displaced.length;
  final _ObservationMerge _observations;
  int get addedObservations=>_observations.accepted.length;
  int get displacedObservations=>_observations.displaced.length;
  int get historyConflicts=>_history.conflicts.length;

  // Replacements are evaluated against their own preview. In particular
  // replacing follows can change the destinations of tags and alerts.
  Set<DataPart> get replacementConflicts=>{
    if (historyConflicts>0) DataPart.history,
    if (sameIdConflicts>0) DataPart.follows,
    if (hasTagConflicts) DataPart.tags,
    if (hasAlertConflicts) DataPart.settings,
  };
  final int historyLimit;
  final String _favorites;
  final Map<String,String> _retainedTags;
  final bool previouslyImported;
  // The three fields are a single choice. A deliberately cleared local
  // selection is still a choice, even when its enabled flag is missing.
  final bool keepsAlertScope;
  // Used only by the two destructive follow-replacement confirmations.
  final ({int removed,bool pauses}) alertImpact;
  int get retainedTagCount=>_retainedTags.length;
  int get historyCount => _history.existing.length;
  int get fullHistoryCount => historyCount+_history.additions.length;
  int get omitted => historyLimit==0 ? 0 :
      (fullHistoryCount-historyLimit).clamp(0,_history.additions.length).toInt();

  // Compare only the data on which an explicit destructive choice depended.
  // A new visit in another window need not prevent importing a note.
  void _check(TransferReview before, Set<String> notesToReplace, Set<int> linkChoices,
      bool increase, bool replaceFollows) {
    if (before._signature!=_signature || before._snapshotAtPreview!=_snapshotAtPreview) {
      throw const TransferChanged();
    }
    if (omitted!=before.omitted || keepsAlertScope!=before.keepsAlertScope) {
      throw const TransferChanged();
    }
    if (replaceFollows && (_favorites!=before._favorites || alertImpact!=before.alertImpact)) {
      throw const TransferChanged();
    }
    void checkTargets(Map<String,String?> current,Map<String,String?> seen) {
      if (current.length!=seen.length || current.entries.any((entry)=>
          !seen.containsKey(entry.key) || entry.value!=seen[entry.key])) throw const TransferChanged();
    }
    checkTargets(_followMatches,before._followMatches);
    checkTargets(_tagMatches,before._tagMatches);
    checkTargets(_alertMatches,before._alertMatches);
    if (sameIdConflicts!=before.sameIdConflicts) throw const TransferChanged();
    if (historyConflicts!=before.historyConflicts ||
        !_history.conflicts.containsAll(before._history.conflicts)) throw const TransferChanged();
    if (increase && (before.historyLimit!=historyLimit ||
        !_same(before._history.existing.keys,_history.existing.keys))) throw const TransferChanged();
    if (!_additions.matches(before._additions)) throw const TransferChanged();
    if (notesToReplace.isNotEmpty) {
      final old={for(final n in before.notes) n.room.id.key:n};
      final now={for(final n in notes) n.room.id.key:n};
      for (final key in notesToReplace) {
        final previous=old[key], current=now[key];
        if (previous==null || current==null || current.localAt!=previous.localAt ||
            current.local!=previous.local || previous.incoming!=current.incoming ||
            previous.incomingAt!=current.incomingAt) throw const TransferChanged();
      }
    }
    for (final i in linkChoices) {
      if (i<0 || i>=before.associations.length || i>=associations.length) throw const TransferChanged();
      final old=before.associations[i], now=associations[i];
      if (now.exceedsLimit || !_same(now._groups,old._groups) ||
          !_same(now._members.map((e)=>e.id.key),old._members.map((e)=>e.id.key)) ||
          !_same(now.existing.map((e)=>e.length),old.existing.map((e)=>e.length))) {
        throw const TransferChanged();
      }
    }
  }

  static bool _same<T>(Iterable<T> left,Iterable<T> right) {
    final it=right.iterator;
    for (final entry in left) {
      if (!it.moveNext() || entry!=it.current) return false;
    }
    return !it.moveNext();
  }
}

final class TransferChanged implements Exception {
  const TransferChanged();
}

extension RestoreReview on RoomStore {
  _HistoryRestore _reviewHistory(TransferPlan plan,String? Function(String) resolveOwner) {
    final existing=<String,int?>{
      for (final row in _db.select("SELECT identity,at FROM library WHERE kind='history' ORDER BY seq DESC"))
        row['identity'] as String:row['at'] as int?,
    };
    final cards={for (final room in plan.history) room.id.key:room};
    final keys={...cards.keys,for (final (key,_) in plan.visits)
      if (plan._presenters.containsKey(key) || plan._unattributed(key)) key};
    final conflicts=<String>{};
    // Check even an older or undated card. Its visits can be more recent
    // than the stored card. A selected journal may also have an owner
    // constraint from an unselected Red follow in the same backup.
    final check=<String>[];
    for (final key in keys) {
      // A journal entry can silently attach to the next visit even if
      // this device has no matching history yet. Check follows as well.
      final detached=plan._deviceTransfer && !cards.containsKey(key);
      if (detached ? resolveOwner(key)==null :
          plan._presenters.containsKey(key) && plan._presenters[key]==null) {
        conflicts.add(key);
      } else if (existing.containsKey(key) &&
          (key.startsWith('xiaohongshu:') || cards[key]?.userId.isNotEmpty==true)) {
        check.add(key);
      }
    }
    // Read only overlapping cards, bounded per query even for a large library.
    for (var start=0;start<check.length;start+=256) {
      final batch=check.sublist(start,start+256<check.length?start+256:check.length);
      final slots=List.filled(batch.length,'?').join(',');
      for (final row in _db.select("SELECT identity,data FROM library WHERE kind='history' AND identity IN ($slots)",batch)) {
        final key=row['identity'] as String;
        final local=RoomStore._localRoom(row['data'] as String);
        if (local.id.key!=key) throw const FormatException('房间数据无效');
        final card=cards[key];
        final mark=plan._presenters[key];
        final otherOwner=mark!=null
            ?RedTransferOwners.fingerprint(key,local.userId)!=mark
            :plan._unattributed(key) || card!=null && card.userId.isNotEmpty && local.userId!=card.userId;
        if (local.userId.isNotEmpty && otherOwner ||
            local.redHostVerified && card!=null && local.broadcastId!=card.broadcastId) {
          conflicts.add(key);
        }
      }
    }
    final additions=plan.history.where((room)=>
        !existing.containsKey(room.id.key) && !conflicts.contains(room.id.key)).toList();
    return _HistoryRestore(existing,additions,conflicts);
  }

  TransferReview reviewTransfer(TransferPlan plan,{bool replacing=false}) =>
      _readTransfer(() => _reviewTransfer(plan, replacing));

  TransferReview _reviewTransfer(TransferPlan plan, bool replacing) {
    final differences=<NoteDifference>[];
    final newNotes=<String>{};
    var localNotes=0;
    if (plan.notes.isNotEmpty) {
      final local={for(final r in _db.select('SELECT identity,note,updated FROM room_notes'))
        r['identity'] as String:(r['note'] as String,r['updated'] as int)};
      localNotes=local.length;
      for (final (room,text,at) in plan.notes) {
        final pair=local[room.id.key];
        if (pair==null) {
          newNotes.add(room.id.key);
        } else if (pair.$1!=text) {
          differences.add((room:room,local:pair.$1,localAt:pair.$2,incoming:text,incomingAt:at));
        }
      }
    }
    final limit=preferenceRules['historyLimit']!.normalize(
        preference('historyLimit') ?? plan.settings['historyLimit']) as int;
    final links=<AssociationProposal>[], fresh=<AssociationProposal>[];
    if (plan.groups.isNotEmpty) {
      for (final proposal in _linkComponents(plan.groups)) {
        (proposal.existing.isEmpty?fresh:links).add(proposal);
      }
    }
    // The separate "replace follows" action is offered on a merge preview.
    // Compare row data, timestamps and order even if the same IDs remain.
    final favorites=!replacing && plan.favorites.isNotEmpty
        ?_snapshot(plan,const {DataPart.follows}):'';
    final parts=replacing?plan.sections.keys.toSet():const <DataPart>{};
    final matches=<String,String?>{},tagMatches=<String,String?>{};
    RedFollowIndex? index;
    var sameIdConflicts=0;
    final replacingFollows=parts.contains(DataPart.follows);
    for (final room in plan.favorites) {
      if (room.id.source!='xiaohongshu') continue;
      final local=index??=_readRedFollows();
      if (!local.contains(room)) continue;
      final existing=local.match(room);
      // An exact number wins normal room lookup. During import it must
      // never silently move dates or existing local alerts to another host.
      if (existing!=null && existing.id==room.id) {
        final host=RedLiveLink.presenter(room.userId);
        if (host.isNotEmpty && existing.userId.isNotEmpty &&
            RedLiveLink.presenter(existing.userId)!=host) {
          matches[room.id.key]=null;
          sameIdConflicts++;
        }
      } else if (!replacingFollows) {
        matches[room.id.key]=existing?.id.key;
      }
    }
    String? resolveOwner(String key) {
      const prefix='xiaohongshu:';
      if (!key.startsWith(prefix)) return key;
      if (plan._unknownOwner(key)) return null;
      if (replacingFollows) return key;
      final room=Room(RoomId('xiaohongshu',key.substring(prefix.length)),name:'',title:'');
      final local=index??=_readRedFollows();
      if (!local.contains(room)) return key;
      final target=local.match(room);
      final mark=plan._presenters[key];
      if (target==null || mark!=null && target.userId.isNotEmpty &&
          RedTransferOwners.fingerprint(key,target.userId)!=mark) return null;
      return target.id.key;
    }
    void resolveTargets(Iterable<String> keys,Map<String,String?> targets) {
      for (final key in keys) {
        final resolved=resolveOwner(key);
        if (resolved!=key) targets[key]=resolved;
      }
    }
    final history=_reviewHistory(plan,resolveOwner);
    resolveTargets(plan.tags.keys,tagMatches);
    final keepsAlertScope=!parts.contains(DataPart.settings) &&
        plan.settings.keys.any(PortablePreferences.alertScopeKeys.contains) &&
        PortablePreferences.alertScopeKeys.any((key)=>
            _db.select('SELECT 1 FROM preferences WHERE name=?',[key]).isNotEmpty);
    final alertMatches=<String,String?>{};
    final alerts=plan.settings['liveAlertRoomKeys'];
    if (!keepsAlertScope && alerts is List) {
      resolveTargets(alerts.whereType<String>(),alertMatches);
    }
    var impact=(removed:0,pauses:false);
    if (plan.favorites.isNotEmpty) {
      Object? after(String key)=>!keepsAlertScope && !alertMatches.containsValue(null) && plan.settings.containsKey(key)
          ?plan.settings[key]:preference(key);
      final raw=after('liveAlertRoomKeys');
      if (raw is List && raw.isNotEmpty) {
        final target={for (final room in plan.favorites) room.id.key};
        // Keep device-only rows exactly as _replaceSections does.
        for (final row in _db.select("SELECT identity FROM library WHERE kind='follow' AND NOT ("+
            _ReplaceSelection._platform+')')) {
          target.add(row['identity'] as String);
        }
        final result=RoomStore._remainingAlerts(raw,after('liveAlertTagIds'),target.contains);
        impact=(removed:result.removed,pauses:result.removed>0 && result.empty && after('liveAlertEnabled')==true);
      }
    }
    final retained=_retainedTagInfo(plan,parts);
    final snapshot=replacing?_snapshot(plan,parts,retainedTags:retained):'';
    return TransferReview._(plan.signature,snapshot,List.unmodifiable(differences),List.unmodifiable(links),
        _DetailAdditions(newNotes,localNotes,fresh),history,
        _reviewObservations(plan.observations),_reviewInteractions(plan.interactions),
        limit,favorites,Map.unmodifiable(retained),
        _db.select('SELECT 1 FROM imports WHERE hash=?',[plan.signature]).isNotEmpty,
        Map.unmodifiable(matches),sameIdConflicts,Map.unmodifiable(tagMatches),
        Map.unmodifiable(alertMatches),keepsAlertScope,impact);
  }

  Iterable<AssociationProposal> _linkComponents(List<List<Room>> input) sync* {
    final existing=<String,List<Room>>{};
    final membership=<String,String>{};
    for (final row in _db.select('SELECT identity,grp,room FROM room_groups ORDER BY rowid')) {
      final name=row['grp'] as String;
      final room=Room.read(jsonDecode(row['room'] as String) as Json);
      if (room.id.key!=row['identity']) throw const FormatException('本机关联记录不一致');
      (existing[name]??=[]).add(room);
      membership[room.id.key]=name;
    }
    // Incoming memberships are disjoint after parsing. Existing groups can
    // bridge many of them. Union by index so each proposal keeps input order.
    final parents=List<int>.generate(input.length,(i)=>i);
    int root(int i) {
      while (parents[i]!=i) {
        parents[i]=parents[parents[i]];
        i=parents[i];
      }
      return i;
    }
    final owner=<String,int>{};
    for (final (index,pack) in input.indexed) {
      for (final room in pack) {
        final group=membership[room.id.key];
        if (group==null) continue;
        final first=root(owner.putIfAbsent(group,()=>index));
        final next=root(index);
        if (next>first) { parents[next]=first; }
        else if (first>next) { parents[first]=next; }
      }
    }
    final parts=<int,List<Room>>{};
    for (final (i,pack) in input.indexed) {
      (parts[root(i)]??=[]).addAll(pack);
    }
    for (final incoming in parts.values) {
      final groups=<String>{};
      final extra=<Room>[];
      for (final room in incoming) {
        final key=membership[room.id.key];
        if (key==null) { extra.add(room); } else { groups.add(key); }
      }
      if (groups.length==1 && extra.isEmpty) continue;
      yield AssociationProposal._(List.unmodifiable(groups),
          List.unmodifiable(groups.map((g)=>List<Room>.unmodifiable(existing[g]!))),
          List.unmodifiable(extra));
    }
  }

  void _writeAssociation(List<Room> rooms,List<String> current) {
    if (rooms.length<2 || rooms.length>RelatedChange.limit ||
        rooms.map((r)=>r.id).toSet().length!=rooms.length) {
      throw const FormatException('关联组大小或成员无效');
    }
    final random=Random.secure();
    final target=current.firstOrNull ??
        base64UrlEncode(List.generate(24,(_)=>random.nextInt(256)));
    for (final group in current) {
      _db.execute('DELETE FROM room_groups WHERE grp=?',[group]);
    }
    for (final member in rooms) {
      _db.execute('INSERT INTO room_groups(identity,grp,room) VALUES(?,?,?)',
          [member.id.key,target,jsonEncode(RelatedChange.record(member))]);
    }
  }

  // Only a newer, dated room card may replace a programme. A journal-only
  // timestamp cannot change which recording or YouTube video is opened.
  void _refreshHistoryCard(Room incoming,bool? replayOrigin) {
    final id=incoming.id;
    final current=_db.select("SELECT data FROM library WHERE kind='history' AND identity=?",
        [id.key]).single['data'] as String;
    final data=jsonDecode(current);
    if (data is! Json) throw const FormatException('房间数据无效');
    final before=Room.read(data,localSnapshot:true);
    if (before.id!=id) throw const FormatException('房间数据无效');
    if (incoming.name.isNotEmpty && incoming.name!=id.value) data['nick']=incoming.name;
    if (incoming.title.isNotEmpty) data['title']=incoming.title;
    if (id.source=='douyin' && incoming.publicHandle.isNotEmpty) data['publicHandle']=incoming.publicHandle;
    // A replay ID already names the video. Keep local artwork; update only
    // the entry context when the newer card actually records that choice.
    if (id.source=='replay' && incoming.status==Broadcast.replay) {
      data['broadcast']=Broadcast.replay.name;
      if (before.userId.isEmpty && incoming.userId.isNotEmpty) data['userId']=incoming.userId;
      if (replayOrigin==true) {
        data['fromArchive']=true;
      } else if (replayOrigin==false) {
        data.remove('fromArchive');
      }
    }
    if (const {'baidulive','jdlive','youtube'}.contains(id.source) &&
        incoming.status!=Broadcast.unknown) {
      final replacement=incoming.toJson(history:true);
      if (before.userId.isEmpty && incoming.userId.isNotEmpty) data['userId']=incoming.userId;
      // Retire fields tied to the previous programme, including its poster
      // and watch link. No arbitrary media or image URL comes from the file.
      for (final field in const ['title','area','areaId','broadcast','status','isRecord','startedAt',
          'baiduRecordingId','fromArchive','broadcastId','upcoming','scheduledFor','link',
          'cover','onlineViewers','popularity','listingNotice']) {
        if (replacement.containsKey(field)) {
          data[field]=replacement[field];
        } else {
          data.remove(field);
        }
      }
    }
    final encoded=jsonEncode(data);
    if (encoded!=current) {
      _db.execute("UPDATE library SET data=? WHERE kind='history' AND identity=?",[encoded,id.key]);
    }
  }

  /// Carry the display timestamp without inventing a journal entry. New items
  /// fill free slots only. Existing rows are never trimmed as an import side effect.
  bool _restoreRecent(TransferPlan plan,TransferReview live,bool grow) {
    if (plan.history.isEmpty && plan.visits.isEmpty) return false;
    final old=live._history.existing;
    final add=live._history.additions;
    final conflicts=live._history.conflicts;
    final count=grow ? add.length : add.length-live.omitted;
    var changed=false;
    if (grow && live.omitted>0) {
      setPreference('historyLimit',live.fullHistoryCount);
      changed=true;
    }
    for (final room in plan.history) {
      final key=room.id.key;
      final at=plan.historyDates[key];
      if (!old.containsKey(key) || conflicts.contains(key) ||
          at==null || at<=(old[key]??0)) continue;
      _refreshHistoryCard(room,plan._replayOrigins[key]);
      _db.execute("UPDATE library SET at=? WHERE kind='history' AND identity=?",[at,key]);
      changed=true;
    }
    for (final room in add.take(count)) {
      final key=room.id.key;
      _retireDouyuCard(key);
      _db.execute("INSERT INTO library(kind,identity,data,seq,at) VALUES ('history',?,?,0,?)",
          [key,jsonEncode(room.toJson(history:true)),plan.historyDates[key]]);
      changed=true;
    }
    // The file receipt is not evidence that the viewer still has these
    // visits. Replay actual journal records alongside recent rooms on retry.
    var journalChanged=false;
    if (plan.visits.isNotEmpty) {
      final before=_db.select('SELECT total_changes() AS n').single['n'];
      final insert=_db.prepare('INSERT OR IGNORE INTO watch_journal(identity,at) VALUES (?,?)');
      try {
        for (final (id,at) in plan.visits) {
          if (!conflicts.contains(id)) insert.execute([id,at]);
        }
      } finally {
        insert.close();
      }
      journalChanged=before!=_db.select('SELECT total_changes() AS n').single['n'];
    }
    if (!changed && !journalChanged) return false;
    // A journal can arrive before or after the card. Keep the original
    // order for ties, followed by newly inserted cards in file order.
    final order=_db.select("""
      SELECT l.identity FROM library l WHERE l.kind='history'
      ORDER BY ${_HistoryStore._seenSql} DESC,l.seq DESC,l.rowid ASC
    """);
    final update=_db.prepare("UPDATE library SET seq=? WHERE kind='history' AND identity=? AND seq<>?");
    try {
      for (final (i,row) in order.indexed) {
        final key=row['identity'] as String;
        final seq=order.length-i;
        update.execute([seq,key,seq]);
      }
    } finally {
      update.close();
    }
    return true;
  }

  bool _restoreDetails(TransferPlan plan,TransferReview live,Set<String> noteChoices,Set<int> joins) {
    var changed=false;
    final additions=live._additions;
    if (additions.localNotes+additions.noteKeys.length>10000) {
      throw const FormatException('备注总数超过上限');
    }
    for (final (room,text,at) in plan.notes) {
      final key=room.id.key;
      if (additions.noteKeys.contains(key)) {
        _db.execute('INSERT INTO room_notes(identity,room,note,updated) VALUES (?,?,?,?)',
            [key,jsonEncode(RelatedChange.record(room)),text,at]);
      } else if (noteChoices.contains(key)) {
        _db.execute('UPDATE room_notes SET room=?,note=?,updated=? WHERE identity=?',
            [jsonEncode(RelatedChange.record(room)),text,at,key]);
      } else {
        continue;
      }
      changed=true;
    }
    for (final entry in [...additions.groups,for(final index in joins) live.associations[index]]) {
      _writeAssociation(entry._members,entry._groups);
      changed=true;
    }
    if (changed && plan.groups.isNotEmpty &&
        (_db.select('SELECT COUNT(*) AS n FROM room_groups').single['n'] as int)>10000) {
      throw const FormatException('关联房间总数超过上限');
    }
    return changed;
  }
}
