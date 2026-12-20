part of 'astra_adapters.dart';

/// Public metadata from a user-selected Neon database. Deliberately local:
/// no network lookups, resolved streams, cache files or service endpoints.
final class MusicTransfer {
  const MusicTransfer._(this.tracks,this.lists,this.artists,this.albums,this.likes,this.recent,
      this.queue,this.current,this.currentCid,this.position,this.skipped);
  static const none=MusicTransfer._({},{},{},{},[],[],[],null,null,0,0);
  final Map<String,Json> tracks,albums;
  final Map<String,List<String>> lists;
  final Map<String,String> artists;
  final List<String> likes,recent,queue;
  final String? current,currentCid;
  final int position,skipped;
  bool get empty=>tracks.isEmpty && lists.isEmpty && artists.isEmpty && albums.isEmpty;
  static const _records={
    'music.library.playlists','music.library.albums','music.library.folders',
    'music.library.ups','music.library.liked','music.library.recents','music.session',
  };
  static final _bv=RegExp(r'^BV[a-zA-Z0-9]{10}$');
  static final _uid=RegExp(r'^[1-9][0-9]{0,19}$');
  static String _label(Object? value,int max) {
    if (value is! String || value.length>4096 || value.contains('://') ||
        value.contains('\\') || value.startsWith('/')) return '';
    final safe=value.replaceAll(RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]'),' ').trim();
    if (safe.length<=max) return safe;
    final end=safe.codeUnitAt(max-1);
    return safe.substring(0,end>=0xd800 && end<=0xdbff?max-1:max);
  }
  static String? _positiveId(Object? v) {
    if (v is! String && v is! int) return null;
    return _uid.hasMatch(v.toString())?v.toString():null;
  }
  static String? _art(Object? raw) {
    if (raw is! String || raw.length>2048) return null;
    final value=Uri.tryParse(raw.startsWith('//')?'https:'+raw:raw);
    if (value==null || value.scheme!='https' || value.userInfo.isNotEmpty ||
        value.hasPort || value.hasFragment || value.hasQuery ||
        !const ['hdslb.com','biliimg.com','bilibili.com'].any((s)=>value.host==s||value.host.endsWith('.'+s))) return null;
    return value.toString();
  }

  static MusicTransfer read(Database db,Set<String> tables) {
    if (!tables.contains('meta')) return none;
    final records=<String,Object?>{};
    var skipped=0,bytes=0;
    for (final key in _records) {
      final row=db.select('SELECT length(CAST(value AS BLOB)) AS size FROM meta WHERE key=? LIMIT 1',[key]);
      if (row.isEmpty) continue;
      final size=row.single['size'];
      if (size is! int || size<1 || size>8388608 || bytes+size>25165824) {
        skipped++;continue;
      }
      bytes+=size;
      final value=db.select('SELECT value FROM meta WHERE key=? LIMIT 1',[key]).single['value'];
      if (value is! String) { skipped++;continue; }
      try {
        final decoded=jsonDecode(value);
        if (key=='music.session'?decoded is Json:decoded is List) {
          records[key]=decoded;
        } else {skipped++;}
      } on FormatException { skipped++; }
    }
    Iterable<Json> rows(Object? input,int limit) sync* {
      if (input is! List) return;
      if (input.length>limit) skipped+=input.length-limit;
      for (final item in input.take(limit)) {
        if (item is Json) {yield item;} else {skipped++;}
      }
    }
    final tracks=<String,Json>{};
    final lists=<String,List<String>>{};
    final artists=<String,String>{};
    String? song(Json archive,Json? part) {
      final bv=archive['bvid'];
      final page=part?['page']??1;
      if (bv is! String || !_bv.hasMatch(bv) || page is! int || page<1 || page>10000) {
        skipped++;return null;
      }
      final key='music:'+bv+(page==1?'':'~p'+page.toString());
      if (tracks.containsKey(key)) return key;
      if (tracks.length>=5000) {skipped++;return null;}
      final creator=archive['owner'];
      final id=creator is Json?_positiveId(creator['mid']):null;
      final name=creator is Json?_label(creator['name'],120):'';
      final clip=_label(part?['title'],256),title=_label(archive['title'],256);
      final cover=_art(archive['cover']);
      tracks[key]={
        'platform':'replay','roomId':key,'broadcast':'replay','nick':name,
        'title':clip.isNotEmpty?clip:title.isEmpty?bv:title,
        if (id!=null) 'userId':id,if (cover!=null) 'cover':cover,
      };
      return key;
    }
    String? track(Json row) {
      final archive=row['archive'],part=row['part'];
      if (archive is! Json || part is! Json) {skipped++;return null;}
      return song(archive,part);
    }
    List<String> collection(Object? input,int limit)=>
        rows(input,limit).map(track).whereType<String>().toSet().toList();
    void add(String title,Iterable<String> items) {
      if (title.isEmpty || lists.length>=200 && !lists.containsKey(title)) {skipped++;return;}
      final values=<String>{...?lists[title],...items};
      if (values.length>1000) skipped+=values.length-1000;
      lists[title]=values.take(1000).toList();
    }
    final likes=collection(records['music.library.liked'],1000);
    final recent=collection(records['music.library.recents'],200);
    for (final artist in rows(records['music.library.ups'],512)) {
      final id=_positiveId(artist['mid']),name=_label(artist['name'],120);
      if (id==null || name.isEmpty) {skipped++;continue;}
      artists.putIfAbsent(id,()=>name);
    }
    final saved=records['music.session'];
    final queue=<String>[];
    String? current,currentCid;
    var position=0;
    var positionValid=true;
    if (saved is Json && saved['tracks'] is List) {
      final raw=saved['tracks'] as List;
      final index=saved['index'];
      final keys=<String>{};
      for (final (i,item) in raw.take(1000).indexed) {
        if (item is! Json) {skipped++;continue;}
        final key=track(item);
        if (key==null) continue;
        keys.add(key);
        if (i==index) {
          current=key;
          // Use the selected occurrence's identity, not metadata from the
          // first equal track in likes or another copy in the same queue.
          final part=item['part'] as Json;
          final cid=part['cid'];
          if (cid!=null && cid!=0 && cid!='0') {
            currentCid=_positiveId(cid);
            positionValid=currentCid!=null;
          }
        }
      }
      if(raw.length>1000)skipped+=raw.length-1000;
      queue.addAll(keys);
      final ms=saved['positionMs'];
      if (current!=null && ms is int && ms>0 && ms<604800000 && positionValid) {
        position=ms;
      } else if (ms!=null && ms!=0) {
        skipped++;
      }
    } else if (saved!=null) {
      skipped++;
    }
    // Pins sort first. Other lists keep their stored order on ties.
    final named=rows(records['music.library.playlists'],200).indexed.toList();
    int pin(Json r)=>r['pinnedAt'] is int?r['pinnedAt'] as int:0;
    named.sort((a,b){
      final order=pin(b.$2).compareTo(pin(a.$2));
      return order==0?a.$1.compareTo(b.$1):order;
    });
    for(final (_,list) in named) {
      final title=_label(list['name'],64);
      if (title.isEmpty || list['tracks'] is! List) {skipped++;continue;}
      add(title,collection(list['tracks'],1000));
    }
    Iterable<String> albums(Object? input) sync* {
      var count=0;
      for (final item in rows(input,1000)) {
        final parts=item['parts'];
        if (parts is List && parts.isNotEmpty) {
          for (final part in rows(parts,1000)) {
            if (++count>1000) {skipped++;return;}
            final key=song(item,part);
            if (key!=null) yield key;
          }
        } else {
          if (++count>1000) {skipped++;return;}
          final key=song(item,null);
          if (key!=null) yield key;
        }
      }
    }
    // Keep the original work distinct from part one. Retain the flat
    // playlist as well, including previously imported tracks and their order.
    final works=<String,Json>{};
    final rawAlbums=records['music.library.albums'];
    if (rawAlbums is List) {
      for (final album in rawAlbums.take(1000).whereType<Json>()) {
        final bv=album['bvid'];
        if (bv is! String || !_bv.hasMatch(bv)) continue;
        final key='music:'+bv;
        final owner=album['owner'];
        final author=owner is Json?_label(owner['name'],120):'';
        final uid=owner is Json?_positiveId(owner['mid']):null;
        final title=_label(album['title'],256),cover=_art(album['cover']);
        works.putIfAbsent(key,()=> <String,Object?>{
          'platform':'replay','roomId':key,'broadcast':'replay','nick':author,
          'title':title.isEmpty?bv:title,if (uid!=null) 'userId':uid,if (cover!=null) 'cover':cover,
        });
      }
    }
    final savedAlbums=albums(rawAlbums).toList();
    if (savedAlbums.isNotEmpty) add('旧版收藏专辑',savedAlbums);
    for (final v in rows(records['music.library.folders'],200)) {
      final folder=v['folder'];
      final title=folder is Json?_label(folder['title'],56):'';
      if (title.isEmpty || v['archives'] is! List) {skipped++;continue;}
      add('收藏夹 · '+title,albums(v['archives']));
    }
    return MusicTransfer._(tracks,lists,artists,works,likes,recent,queue,current,currentCid,position,skipped);
  }

  static const _key='media.localLibrary.v1';
  static const _last='media.lastSong.v1';

  /// Build an additive change using only the snapshot shown in the preview.
  /// Reject the entire music section on capacity conflicts, never trim local
  /// collections to make room for an incoming library.
  MusicMerge? preview(Library store) {
    if (empty) return null;
    final snapshot=store.preference(_key);
    if (snapshot!=null && snapshot is! Json) return null;
    final saved=snapshot is Json?snapshot:<String,Object?>{};
    for (final key in const ['tracks','lists','artists','albums','likes','recent','queue']) {
      if (saved.containsKey(key) && saved[key] is! List) return null;
    }
    final entries=<Object?>[...?(saved['tracks'] as List?)];
    final names=<Object?>[...?(saved['artists'] as List?)];
    final works=<Object?>[...?(saved['albums'] as List?)];
    final shelves=<Object?>[...?(saved['lists'] as List?)];
    final favorites=<Object?>[...?(saved['likes'] as List?)];
    final history=<Object?>[...?(saved['recent'] as List?)];
    final play=<Object?>[...?(saved['queue'] as List?)];
    if (entries.any((row)=>row is! Json || row['roomId'] is! String) ||
        names.any((row)=>row is! Json || row['id'] is! String) ||
        works.any((row)=>row is! Json || row['roomId'] is! String) ||
        shelves.any((row)=>row is! Json || row['name'] is! String || row['ids'] is! List)) return null;
    final known={for (final row in entries.cast<Json>()) row['roomId']};
    final followed={for (final row in names.cast<Json>()) row['id']};
    final knownAlbums={for (final row in works.cast<Json>()) row['roomId']};
    final newAlbums=albums.entries.where((e)=>!knownAlbums.contains(e.key)).toList();
    works.addAll(newAlbums.map((item)=>item.value));
    if (works.length>1000) return null;
    final collect=Map<String,List<String>>.of(lists);
    final useQueue=play.isEmpty && queue.isNotEmpty;
    if (!useQueue && queue.isNotEmpty && jsonEncode(queue)!=jsonEncode(play)) {
      const name='旧版播放队列';
      collect[name]=<String>{...?collect[name],...queue}.toList();
    }
    var changedLists=0;
    for(final entry in collect.entries) {
      final i=shelves.indexWhere((item)=>(item as Json)['name']==entry.key);
      final Json current=i<0?{'name':entry.key,'ids':const []}:shelves[i] as Json;
      final ids=current['ids'] as List;
      final seen=ids.toSet();
      final next=[...ids,...entry.value.where(seen.add)];
      if (next.length>1000) return null;
      if (i>=0 && next.length==ids.length) continue;
      final item={...current,'ids':next};
      if (i<0) {shelves.add(item);} else {shelves[i]=item;}
      changedLists++;
    }
    final newArtists=artists.entries.where((e)=>!followed.contains(e.key)).toList();
    names.addAll(newArtists.map((e)=>{'id':e.key,'name':e.value}));
    final newLikes=likes.where(favorites.toSet().add).toList();
    favorites.addAll(newLikes);
    final newRecent=recent.where(history.toSet().add).toList();
    final free=200-history.length;
    if (free<0) return null;
    history.addAll(newRecent.take(free));
    if (useQueue) play.addAll(queue);
    final needed={
      ...favorites,...history,...play,
      for (final row in shelves.cast<Json>()) ...(row['ids'] as List),
    };
    final fresh=tracks.entries.where((e)=>needed.contains(e.key)&&!known.contains(e.key)).toList();
    entries.addAll(fresh.map((e)=>e.value));
    if (entries.length>5000||shelves.length>200||favorites.length>1000||
        names.length>512||play.length>1000) return null;
    final expected=<String,Object?>{_key:snapshot};
    final updates=<String,Object?>{};
    final extraHistory=newRecent.take(free).length;
    if (changedLists!=0 || newAlbums.isNotEmpty || fresh.isNotEmpty || newArtists.isNotEmpty || newLikes.isNotEmpty ||
        extraHistory>0 || useQueue) {
      updates[_key]=<String,Object?>{
        ...saved,'tracks':entries,'artists':names,'albums':works,'lists':shelves,'likes':favorites,
        'recent':history,'queue':play,if(useQueue)'now':current??queue.first,
      };
      if (useQueue && current!=null && position>0 && store.preference(_last)==null &&
          store.preference('musicResumeOnOpen')==true) {
        expected[_last]=null;
        expected['musicResumeOnOpen']=true;
        updates[_last]={'song':current,'time':position,if (currentCid!=null) 'cid':currentCid};
      }
    }
    return MusicMerge._(this,expected,updates,fresh.length,changedLists,newArtists.length,newAlbums.length,
        newLikes.length,extraHistory,useQueue,skipped+newRecent.length-extraHistory);
  }
}

final class MusicMerge {
  const MusicMerge._(this._source,this._expected,this._updates,this.tracks,this.lists,this.artists,this.albums,
      this.likes,this.recent,this.queue,this.skipped);
  final MusicTransfer _source;
  final Json _expected,_updates;
  final int tracks,lists,artists,albums,likes,recent,skipped;
  final bool queue;
  bool get changed=>_updates.isNotEmpty;

  bool _commit(RoomStore store,MusicTransfer source) {
    if (!identical(source,_source)) throw const TransferChanged();
    for (final entry in _expected.entries) {
      if (jsonEncode(store.preference(entry.key))!=jsonEncode(entry.value)) throw const TransferChanged();
    }
    _updates.forEach(store.setPreference);
    return changed;
  }
}
