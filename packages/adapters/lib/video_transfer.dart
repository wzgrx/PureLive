part of 'astra_adapters.dart';

enum VideoImportPart { progress, search, preferences, replays, douyuHistory }

typedef _DouyuVisit = ({Room room,int at});

/// Catalogue marks take precedence over archived parts and old page keys.
/// Check the fallback keys as well, including zero (finished or restarted).
final class _VideoPositions {
  _VideoPositions(this.store) {
    final raw=store.preference(VideoBookmark.key);
    catalog=raw==null?const {}:raw is Json?raw:null;
  }

  final Library store;
  late final Json? catalog;
  final _pages=<String,bool>{};

  bool hasRecording(String stem,{bool pagesOnly=false}) {
    final db=store;
    if (db is! RoomStore) {
      return store.preference(stem)!=null || !pagesOnly && store.preference(stem+'~last')!=null;
    }
    // Stems are validated BV or episode numbers. Both branches use the
    // preference name index, without loading the user's other videos.
    final pattern=stem+(pagesOnly?'~[ps]*':'~*');
    return db._db.select('SELECT 1 FROM preferences WHERE name=? OR name GLOB ? LIMIT 1',
        [stem,pattern]).isNotEmpty;
  }

  bool accepts(VideoBookmark mark) {
    if (catalog==null || catalog!.containsKey(mark.series)) return false;
    final stem=mark.season?'resume.replay:episode:'+mark.episode:VideoTransfer._bili+mark.series;
    if (hasRecording(stem)) return false;
    return store is RoomStore || mark.season || store.preference(stem+'~c'+mark.cid)==null;
  }

  // Old page/segment keys have no stable CID, so no part can safely
  // override them. With CID history only the missing parts can be added.
  bool acceptsPart(String stem) =>
      catalog!=null && !catalog!.containsKey(stem.substring(VideoTransfer._bili.length)) &&
      !_pages.putIfAbsent(stem,()=>hasRecording(stem,pagesOnly:true));
}

/// Only explicit local SQLite restores can contain these device-only sections.
final class VideoTransfer {
  const VideoTransfer._(this.marks,this.searches,this.options,this.ignored,this.replays,this.recent,this._douyuVisits);
  static const none=VideoTransfer._([],[],{},0,{},{},[]);
  static const _bili='resume.replay:bilibili:';
  static const _douyu='resume.replay:douyu:';
  final Map<String,int> replays;
  final Map<String,String> recent;
  final List<_DouyuVisit> _douyuVisits;
  final List<VideoBookmark> marks;
  final List<String> searches;
  final Json options;
  final int ignored;
  bool get empty=>marks.isEmpty && searches.isEmpty && options.isEmpty && replays.isEmpty;

  static VideoTransfer read(Database db,Set<String> tables) {
    if (!tables.contains('meta')) return none;
    var skipped=0;
    Object? value(String key,int limit) {
      final row=db.select('SELECT CASE WHEN length(CAST(value AS BLOB))<=? THEN value END AS content '
          'FROM meta WHERE key=? LIMIT 1',[limit,key]).firstOrNull;
      if (row==null) return null;
      final raw=row['content'];
      if (raw is String) {
        try {return jsonDecode(raw);} on FormatException { /* Count this section once. */ }
      }
      skipped++;
      return null;
    }
    final positions=value('tv_video.progress',2097152);
    final history=value('tv_video.search_history',32768);
    final prefs=value('tv_video.prefs',8192);
    final rows=<VideoBookmark>[];
    if (positions is Json) {
      for (final entry in positions.entries.take(2000)) {
        final item=VideoBookmark.parse(entry.key,entry.value,seconds:true);
        if (item==null) {skipped++;continue;}
        if (item.resumable) rows.add(item);
      }
      if (positions.length>2000) skipped+=positions.length-2000;
      rows.sort((a,b)=>a.updated.compareTo(b.updated));
    } else if (positions!=null) {skipped++;}
    final words=<String>{};
    if (history is List) {
      if (history.length>100) skipped+=history.length-100;
      for (final entry in history.take(100)) {
        if (entry is! String || entry.trim().isEmpty || entry.length>128 ||
            entry.contains('://') || RegExp(r'[\x00-\x1f\x7f]').hasMatch(entry)) {
          skipped++;
          continue;
        }
        words.add(entry.trim());
      }
    } else if (history!=null) {skipped++;}
    final values=<String,Object?>{};
    if (prefs is Json) {
      for (final (old,key) in const [
        ('subtitles','video.caption.enabled'),('danmaku','video.comments.enabled'),
        ('autoNext','video.autoNext'),
      ]) {
        if (prefs[old] is bool) values[key]=prefs[old];
      }
      final quality=prefs['quality'];
      if (quality is int && quality>0 && quality<10000) values['video.quality']=quality.toString();
    } else if (prefs!=null) {skipped++;}
    // These local Neon records have no URLs or session data in the
    // destination. Validate both halves of a part identity before indexing.
    final replays=<String,int>{},recent=<String,String>{};
    final numeric=RegExp(r'^[1-9][0-9]{0,18}$');
    final bv=RegExp(r'^BV[A-Za-z0-9]{10}$');
    for (final (site,key) in const [
      ('huya','huya-archive-progress-v1'),
      ('soop','soop-archive-progress-v1'),
      ('chzzk','chzzk-archive-progress-v1'),
      ('bilibili','bilibili-replay-progress-v1'),
    ]) {
      final entries=value(key,65536);
      if (entries==null) continue;
      if (entries is! Json) { skipped++;continue; }
      if (entries.length>200) skipped+=entries.length-200;
      for (final entry in entries.entries.take(200)) {
        final parts=entry.key.split(':');
        final pos=ReplayParts.milliseconds(entry.value);
        final id=parts.first;
        if (pos==null || !(site=='bilibili'?bv:numeric).hasMatch(id) ||
            parts.length!=(site=='huya'?1:2)) { skipped++;continue; }
        final room=RoomId('replay',site+':'+id);
        if (site=='huya' || site=='chzzk') {
          if (site=='chzzk' && parts.last!='1') { skipped++;continue; }
          replays['resume.'+room.key]=pos;
          continue;
        }
        final index=ReplayParts.of(room);
        if (index==null || !index.valid(parts.last)) { skipped++;continue; }
        replays[index.positionKey(parts.last)]=pos;
        // Neon wrote the most recently visited part first, even at EOF.
        recent.putIfAbsent(index.recentKey,()=>parts.last);
      }
    }
    final visits=<String,_DouyuVisit>{};
    final douyu=value('douyu-vod-history-v1',524288);
    if (douyu is List) {
      final code=RegExp(r'^[A-Za-z0-9]{1,64}$');
      final dates=<String,DateTime>{};
      final videoId=RegExp(r'^[A-Za-z0-9]{8,64}$');
      String label(Object? value,String fallback) {
        final text=value is String?_HistoryStore._display(value):'';
        return text.isEmpty?fallback:text;
      }
      if (douyu.length>200) skipped+=douyu.length-200;
      for (final row in douyu.take(200)) {
        if (row is! Json) { skipped++;continue; }
        final id=row['id'],stamp=row['updated'];
        final pos=ReplayParts.milliseconds(row['position']);
        final time=stamp is String && stamp.length<=64?DateTime.tryParse(stamp):null;
        if (id is! String || !code.hasMatch(id) || time==null || pos==null) {
          skipped++;
          continue;
        }
        final previous=dates[id];
        if (previous!=null && !time.isAfter(previous)) continue;
        dates[id]=time;
        replays['resume.replay:douyu:'+id]=pos;
        // Position-only imports retain their existing compatibility. Only
        // valid Neon video IDs can also create a local, dated history card.
        final at=time.millisecondsSinceEpoch;
        if (!videoId.hasMatch(id) || at<=0 || at>=253402300800000) {
          visits.remove(id);
          continue;
        }
        final author=row['authorId'];
        final room=Room(RoomId('replay','douyu:'+id),status:Broadcast.replay,
            title:label(row['title'],'斗鱼回放 · '+id),name:label(row['authorName'],'斗鱼'),
            userId:author is String && author!='0' && code.hasMatch(author)?author:'',
            fromArchive:row['replay']==true);
        visits[id]=(room:room,at:at);
      }
    } else if (douyu!=null) { skipped++; }
    final ordered=visits.values.toList()..sort((a,b)=>b.at.compareTo(a.at));
    return VideoTransfer._(rows,words.toList(),values,skipped,replays,recent,ordered);
  }

  VideoMerge preview(Library store) => store is RoomStore
      ?store._readTransfer(()=>_preview(store)):_preview(store);

  VideoMerge _preview(Library store) {
    final changes=<VideoImportPart,Json>{};
    final counts=<VideoImportPart,int>{};
    final expected=<String,Object?>{};
    var skipped=ignored;
    // Read reset markers before positions, once for the entire preview.
    // A clear may remove only legacy rows and leave the catalog null.
    final bili=marks.isNotEmpty || replays.keys.any((k)=>k.startsWith(_bili));
    if (bili) expected[VideoBookmark.epoch]=store.preference(VideoBookmark.epoch);
    if (replays.keys.any((k)=>k.startsWith(_douyu))) {
      expected[ReplayParts.douyuEpoch]=store.preference(ReplayParts.douyuEpoch);
    }
    final positions=bili?_VideoPositions(store):null;
    if (marks.isNotEmpty) {
      final local=positions!.catalog;
      if (local!=null) {
        final missing=marks.where(positions.accepts).toList();
        final room=(VideoBookmark.limit-local.length).clamp(0,VideoBookmark.limit);
        final keep=missing.reversed.take(room).toList().reversed;
        skipped+=missing.length-keep.length;
        if (keep.isNotEmpty) {
          counts[VideoImportPart.progress]=keep.length;
          changes[VideoImportPart.progress]={
            for(final mark in keep) mark.series:mark.encode(),
          };
        }
      } else {
        skipped+=marks.length;
      }
    }
    if (searches.isNotEmpty) {
      const key='tv.video.queries';
      final previous=store.preference(key);
      if (previous==null || previous is List && previous.every((v)=>v is String)) {
        final local=previous==null?<String>[]:(previous as List).cast<String>();
        final more=searches.where((word)=>!local.contains(word)).toList();
        final keep=more.take((20-local.length).clamp(0,20)).toList();
        skipped+=more.length-keep.length;
        if (keep.isNotEmpty) {
          expected[key]=previous;
          counts[VideoImportPart.search]=keep.length;
          changes[VideoImportPart.search]={key:[...local,...keep]};
        }
      } else {skipped+=searches.length;}
    }
    final settings=<String,Object?>{};
    for (final entry in options.entries) {
      if (store.preference(entry.key)!=null) continue;
      expected[entry.key]=null;
      settings[entry.key]=entry.value;
    }
    if (settings.isNotEmpty) {
      counts[VideoImportPart.preferences]=settings.length;
      changes[VideoImportPart.preferences]=settings;
    }
    if (replays.isNotEmpty) {
      final updates=<String,Object?>{};
      final localParts=<String>{};
      const prefix=_bili;
      for (final row in replays.entries) {
        final key=row.key;
        final stem=key.split('~').first;
        if (store.preference(key)!=null || stem.startsWith(prefix) && !positions!.acceptsPart(stem)) {
          localParts.add(stem);
          continue;
        }
        expected[key]=null;
        updates[key]=row.value;
      }
      if (updates.isNotEmpty) {
        counts[VideoImportPart.replays]=updates.length;
        for (final item in recent.entries) {
          final stem=item.key.split('~').first;
          if (localParts.contains(stem) || store.preference(item.key)!=null ||
              stem.startsWith(prefix) && positions!.hasRecording(stem)) continue;
          final portion=stem+(stem.startsWith(prefix)?'~c':'~f')+item.value;
          if (!updates.containsKey(portion)) continue;
          expected[item.key]=null;
          updates[item.key]=item.value;
        }
        changes[VideoImportPart.replays]=updates;
      }
    }
    final pending=store is RoomStore?store._pendingDouyu(_douyuVisits):null;
    final visits=pending?.cards??const <_DouyuVisit>[];
    skipped+=pending?.overflow??0;
    if (visits.isNotEmpty) counts[VideoImportPart.douyuHistory]=visits.length;
    return VideoMerge._(this,expected,changes,Map.unmodifiable(counts),skipped,visits);
  }
}

final class VideoMerge {
  const VideoMerge._(this._source,this._before,this._changes,this.counts,this.skipped,this._visits);
  final List<_DouyuVisit> _visits;
  final VideoTransfer _source;
  final Json _before;
  final Map<VideoImportPart,Json> _changes;
  final Map<VideoImportPart,int> counts;
  final int skipped;

  bool _commit(RoomStore store,VideoTransfer video,Set<VideoImportPart> parts) {
    if (!identical(video,_source) || !counts.keys.toSet().containsAll(parts)) {
      throw const TransferChanged();
    }
    final progress=parts.contains(VideoImportPart.progress);
    final history=parts.contains(VideoImportPart.douyuHistory);
    final preferences=parts.where((p)=>p!=VideoImportPart.progress && p!=VideoImportPart.douyuHistory);
    final replays=parts.contains(VideoImportPart.replays)
        ?_changes[VideoImportPart.replays]!:const <String,Object?>{};
    final bili=replays.keys.where((key)=>key.startsWith(VideoTransfer._bili));
    final keys=<String>{
      for (final part in preferences) ..._changes[part]!.keys,
      if (progress || bili.isNotEmpty) VideoBookmark.epoch,
      if (history || replays.keys.any((key)=>key.startsWith(VideoTransfer._douyu))) ReplayParts.douyuEpoch,
    };
    for (final key in keys) {
      if (jsonEncode(store.preference(key))!=jsonEncode(_before[key])) {
        throw const TransferChanged();
      }
    }

    // The write transaction owns the latest catalogue. Revalidate each
    // selected recording and merge only the additions, so other players
    // can still make progress on unrelated titles during the preview.
    if (progress || bili.isNotEmpty) {
      final local=_VideoPositions(store);
      for (final key in bili) {
        final stem=key.split('~').first;
        if (!local.acceptsPart(stem) || key.endsWith('~last') && local.hasRecording(stem)) {
          throw const TransferChanged();
        }
      }
      if (progress) {
        final additions=_changes[VideoImportPart.progress]!;
        final catalog=local.catalog;
        if (catalog==null || additions.length+catalog.length>VideoBookmark.limit) {
          throw const TransferChanged();
        }
        for (final entry in additions.entries) {
          final mark=VideoBookmark.parse(entry.key,entry.value);
          if (mark==null || !local.accepts(mark)) throw const TransferChanged();
        }
        store.setPreference(VideoBookmark.key,{...additions,...catalog});
      }
    }
    if (history) {
      final pending=store._pendingDouyu(_visits).cards;
      if (pending.length!=_visits.length) throw const TransferChanged();
      for (final entry in pending.reversed) {
        store._save('douyuReplay',entry.room,keep:true,at:entry.at);
      }
    }
    for (final part in preferences) {
      _changes[part]!.forEach(store.setPreference);
    }
    return parts.isNotEmpty;
  }
}
