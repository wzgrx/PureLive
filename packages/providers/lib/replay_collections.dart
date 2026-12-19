part of 'astra_providers.dart';

/// Catalogue links identify a creator, not necessarily the creator's live
/// room number. Store only the normalized public id and the selected playlist.
extension _ReplayCollections on ReplayArchive {
  static final _positive=RegExp(r'^[1-9]\d{0,18}$');
  // The archive accepts a wider range of station IDs than the live player.
  static final _station=RegExp(r'^[a-zA-Z0-9_-]{1,64}$');
  static String _soopStation(String raw) {
    if (!_station.hasMatch(raw)) return '';
    final id=raw.toLowerCase();
    return const {'station','vod','live','main'}.contains(id)?'':id;
  }

  static DateTime? _biliDate(Object? raw) {
    // The archive's pubdate is a positive count of Unix seconds.
    final seconds=_number(raw);
    return seconds>0 && seconds<10000000000
        ?DateTime.fromMillisecondsSinceEpoch(seconds*1000,isUtc:true):null;
  }

  static final _archiveName=RegExp(
      r'直播[\s·・_-]*(?:回放|回看|录像|录播|存档|回顾)|录播|live[\s_-]*(?:replay|archive|vod)',
      caseSensitive:false);

  static Room _huyaCreator(String id)=>Room(RoomId('huya','video-'+id),
      name:'UID '+id,title:'直播回放',userId:id);

  Room? _creatorFromAddress(String site,String text) {
    if (site=='soop') {
      final station=_soopStation(text.trim());
      if (station.isNotEmpty) return Room(RoomId(site,station),name:station,title:'直播回放',userId:station);
    }
    if (site=='chzzk') {
      final channel=text.trim().toLowerCase();
      if (_ChzzkRecordings._channel.hasMatch(channel)) {
        return Room(RoomId(site,channel),name:channel,title:'直播回放',userId:channel);
      }
    }
    if (site=='huya') {
      // Bare numbers still name a room. An explicit UID is the same input
      // as the human-facing presenter archive, not another room lookup.
      final direct=RegExp(r'^uid(?:\s+|\s*[:：=]\s*)([1-9][0-9]{0,18})$',
          caseSensitive:false).firstMatch(text.trim());
      if (direct!=null) return _huyaCreator(direct[1]!);
    }
    for(final uri in shareLinks(text)) {
      if (uri.hasPort || uri.userInfo.isNotEmpty ||
          !const {'https','http'}.contains(uri.scheme)) continue;
      final path=uri.pathSegments.where((x)=>x.isNotEmpty).toList();
      if (path.isEmpty) continue;
      if (site=='bilibili' && uri.host=='space.bilibili.com') {
        if (!_positive.hasMatch(path.first) || path.length>3 ||
            path.length>1 && !const {'lists','channel'}.contains(path[1])) continue;
        final uid=path.first;
        final key=path.length==3?path.last:'';
        if (key.isNotEmpty && !_positive.hasMatch(key)) continue;
        final type=uri.queryParameters['type'];
        if (key.isNotEmpty && type!=null && type!='season' && type!='series') continue;
        return Room(RoomId(site,'space-'+uid),name:'UID '+uid,title:'直播回放',userId:uid,
            link:Uri.https(uri.host,key.isEmpty?'/'+uid:'/'+uid+'/lists/'+key,
              key.isEmpty?null:{'type':type??'series'}));
      }
      if (site=='huya' && const {'huya.com','www.huya.com'}.contains(uri.host) &&
          path.length==3 && path[0]=='video' && path[1]=='u' && _positive.hasMatch(path[2])) {
        return _huyaCreator(path[2]);
      }
      if (site=='chzzk' && uri.host=='chzzk.naver.com') {
        final uid=switch(path) {
          [final id] || [final id,'videos'] || ['live',final id]=>id.toLowerCase(),
          _=>'',
        };
        if (_ChzzkRecordings._channel.hasMatch(uid)) {
          return Room(RoomId(site,uid),name:uid,title:'直播回放',userId:uid);
        }
      }
      if (site=='soop' && const {'www.sooplive.com','www.sooplive.co.kr',
          'play.sooplive.com','play.sooplive.co.kr','ch.sooplive.co.kr'}.contains(uri.host)) {
        final uid=switch(path) {
          ['station',final id,'vod'] || [final id]=>_soopStation(id),
          [final id,final no] when _positive.hasMatch(no)=>_soopStation(id),
          _=>'',
        };
        if (uid.isNotEmpty) {
          return Room(RoomId(site,uid),name:uid,title:'直播回放',userId:uid);
        }
      }
    }
    return null;
  }

  /// Share the platform envelope and owner checks. Only the replay picker
  /// restricts titles to archived live broadcasts.
  Future<({List<({ReplayCollection pick,Uri? cover})> entries,bool more})>
      _creatorDirectory(String uid,int page) async {
    if (!_positive.hasMatch(uid)) throw const Failure(Problem.malformed,'作者编号无效');
    final version=viewerGeneration;
    final itemsByKey=<String,({ReplayCollection pick,Uri? cover})>{};
    final data=_map(await _library.response('/x/polymer/web-space/seasons_series_list',
        {'mid':uid,'page_num':page.toString(),'page_size':'20'}));
    if (version!=viewerGeneration) throw const Failure(Problem.cancelled,'账号已更换，请刷新');
    final lists=_map(data['items_lists']);
    if (lists['seasons_list'] is! List || lists['series_list'] is! List) {
      throw const Failure(Problem.malformed,'合集列表格式有变化');
    }
    int received=0;
    for (final season in [false,true]) {
      final items=lists[season?'seasons_list':'series_list'] as List;
      received+=items.length;
      if (received>100) throw const Failure(Problem.malformed,'合集数量异常');
      for (final row in items.whereType<Json>()) {
        final meta=_map(row['meta']);
        final id=_str(meta[season?'season_id':'series_id']);
        final name=_library.label(meta['name']);
        if (_str(meta['mid'])!=uid || !_positive.hasMatch(id) || name.isEmpty) continue;
        final updated=_number(meta['last_update_ts']??meta['mtime']??meta['ptime']);
        final pick=ReplayCollection(id,name,season:season,updated:updated);
        if ((itemsByKey[pick.key]?.pick.updated??-1)<updated) {
          itemsByKey[pick.key]=(pick:pick,cover:_webUrl(meta['cover']??row['cover']));
        }
      }
    }
    final total=_number(_map(lists['page'])['total']);
    return (entries:itemsByKey.values.toList(),more:total>0?page*20<total:received>=20);
  }

  Future<ReplayShelf> _biliShelf(Room creator,String uid,bool Function()? current) async {
    if (!_positive.hasMatch(uid)) throw const Failure(Problem.malformed,'主播编号无效');
    final version=viewerGeneration;
    final url=creator.link;
    if (url!=null && url.host=='space.bilibili.com' && url.pathSegments.length==3 &&
        url.pathSegments.first==uid && url.pathSegments[1]=='lists' && _positive.hasMatch(url.pathSegments.last)) {
      final choice=ReplayCollection(url.pathSegments.last,'指定合集',
          season:url.queryParameters['type']=='season');
      return ReplayShelf(creator,uid,collections:[choice],revision:version);
    }
    final choices=<String,ReplayCollection>{};
    // Stop requesting pages as soon as the user closes or replaces this shelf.
    for (var cursor=1;cursor<=20;cursor++) {
      if (current!=null && !current()) throw const Failure(Problem.cancelled,'回放目录已关闭');
      final batch=await _creatorDirectory(uid,cursor);
      if (version!=viewerGeneration || current!=null && !current()) {
        throw const Failure(Problem.cancelled,'回放目录已关闭');
      }
      for (final row in batch.entries) {
        final pick=row.pick;
        if (!_archiveName.hasMatch(pick.name)) continue;
        if ((choices[pick.key]?.updated??-1)<pick.updated) choices[pick.key]=pick;
      }
      if (!batch.more) break;
      if (cursor==20) throw const Failure(Problem.unsupported,'合集较多，请粘贴具体合集链接');
    }
    final ordered=choices.values.toList()..sort((a,b){
      final result=b.updated.compareTo(a.updated);
      return result!=0?result:a.key.compareTo(b.key);
    });
    if (version!=_playlistViewer) {
      _chosenPlaylists.clear();
      _playlistViewer=version;
    }
    return ReplayShelf(creator,uid,collections:ordered,revision:version,
        preferred:_chosenPlaylists[uid],remember:(key) {
      if (viewerGeneration!=version || _playlistViewer!=version) return;
      _chosenPlaylists.remove(uid);
      if (_chosenPlaylists.length>=100) _chosenPlaylists.remove(_chosenPlaylists.keys.first);
      _chosenPlaylists[uid]=key;
    });
  }

  Future<Json> _biliPage(ReplayShelf index,ReplayCollection choice,int page) async {
    if (!index.collections.contains(choice) || index.revision!=viewerGeneration) {
      throw const Failure(Problem.cancelled,'账号或合集已更换，请刷新');
    }
    return _creatorVideos(index.uid,choice,page);
  }

  // A part number is a position in the current list. Bind the selected
  // content to its CID before requesting media, even after a reorder.
  static Map<int,({String cid,Json data})> _biliParts(Json info) {
    final raw=info['pages'];
    if (raw!=null && (raw is! List || raw.length>10000)) {
      throw const Failure(Problem.malformed,'回放分段数量异常');
    }
    final parts=<int,({String cid,Json data})>{};
    if (raw is! List || raw.isEmpty) {
      final cid=_str(info['cid']);
      if (_OnDemand._id.hasMatch(cid)) parts[1]=(cid:cid,data:info);
      return parts;
    }
    final disputed=<int>{};
    for (final row in raw.whereType<Json>()) {
      final number=_number(row['page']);
      final cid=_str(row['cid']);
      if (number<1 || number>10000 || !_OnDemand._id.hasMatch(cid) || disputed.contains(number)) continue;
      final previous=parts[number];
      if (previous==null) {
        parts[number]=(cid:cid,data:row);
      } else if (previous.cid!=cid) {
        disputed.add(number);
        parts.remove(number);
      }
    }
    return parts;
  }

  Future<Json> _creatorVideos(String uid,ReplayCollection choice,int page) async {
    if (!_positive.hasMatch(uid) || !_positive.hasMatch(choice.id)) {
      throw const Failure(Problem.malformed,'合集编号无效');
    }
    final body=_map(await _library.response(
      choice.season?'/x/polymer/web-space/seasons_archives_list':'/x/series/archives',
      choice.season?{'mid':uid,'season_id':choice.id,'sort_reverse':'false',
        'page_num':page.toString(),'page_size':'20'}:
        {'mid':uid,'series_id':choice.id,'only_normal':'true','sort':'desc',
          'pn':page.toString(),'ps':'20'}));
    final meta=_map(body['meta']);
    final actual=_str(meta[choice.season?'season_id':'series_id']);
    final owner=_str(meta['mid']);
    if (body['archives'] is! List || (body['archives'] as List).length>100 ||
        actual.isNotEmpty && actual!=choice.id || owner.isNotEmpty && owner!=uid) {
      throw const Failure(Problem.malformed,'平台返回了其他合集');
    }
    return body;
  }
}
