part of 'astra_providers.dart';

/// A public video page may identify an owner even when the current
/// recommendation pages do not include the room. Never infer ownership
/// from the page title, recommended videos, or arbitrary profile links.
final class _LiveMeSubjects extends _ShareSubjects {
  _LiveMeSubjects(super.source,this.video);
  final String video;
  final _people=<String,Uri>{};
  var _original=false,_videoAuthor=false;
  int _bylines=0,_count=0;
  Json? _live,_publication;
  final _encodings=<Json>[];
  bool _primary=false;

  @override
  void url(Object? raw,{required bool author,bool canonical=false}) {
    if (raw is! String || raw.trim().isEmpty || raw.startsWith('#')) return;
    if (++_count>64 || raw.length>4096) { _invalid=true;return; }
    final target=LiveMeLink.target(source,raw.trim());
    if (target==null) { _invalid=true;return; }
    if (target.key.startsWith('v-')) {
      // An inline Person can use a fragment of the video document as
      // its node ID; it is never itself a second, competing user URL.
      if (target.key==video && raw.contains('#') && author) return;
      if (target.key!=video || author) { _invalid=true;return; }
      _original=true;
      return;
    }
    if (author) _bylines++;
    _people[target.key]=target.page;
    if (_people.length>1) _invalid=true;
  }

  Uri? get presenter=>_invalid || _bylines>0 && !_original?null:_people.values.singleOrNull;

  @override
  void _entity(Json entity,{bool primary=false}) {
    final isVideo=_ShareSubjects._type(entity,'VideoObject');
    final bound=primary || _pageClaim(entity['mainEntityOfPage']);
    if (isVideo && !primary && entity['mainEntityOfPage']!=null && !bound) return;
    if (isVideo && bound) _original=true;
    if (identical(_live,entity)) {
      // WebPage.mainEntity and VideoObject.mainEntityOfPage may point
      // back to each other. Reading both edges is not a second player.
      if (bound) _primary=true;
      return;
    }
    final before=_bylines;
    super._entity(entity,primary:primary);
    if (!isVideo || _invalid) return;
    if (_live!=null) {
      _live=const <String,Object?>{};
      _publication=null;
      _encodings.clear();
      return;
    }
    // A document byline can identify the presenter for navigation. It
    // does not identify a different, uncredited video in another script.
    _videoAuthor=_bylines>before;
    _live=entity;
    _primary=bound;
    _readEncodings(entity);
    // Resolve the live event while this script's graph is still in scope.
    // Do not merge partial declarations or follow an off-page reference.
    final raw=entity['publication'];
    final node=raw is List?raw.singleOrNull:raw;
    final linked=_subject(node);
    if (linked!=null) {
      if (node is String || node is Json && _ShareSubjects._referenceOnly(node)) _publication=linked;
    } else if (node is Json) {
      _publication=node;
    }
  }

  // Schema.org encoding and associatedMedia describe representations of
  // this video. Keep only explicitly linked, same-script records. Never
  // walk related items, embed URLs, linked documents or secondary players.
  void _readEncodings(Json video) {
    for (final field in const ['encoding','associatedMedia']) {
      final raw=video[field];
      if (raw==null) continue;
      final values=raw is List?raw:<Object?>[raw];
      if (values.length>16) continue;
      for (final ref in values) {
        if (_encodings.length>=16) return;
        final linked=_subject(ref);
        final Json node;
        if (linked!=null) {
          if (ref is! String && !(ref is Json && _ShareSubjects._referenceOnly(ref))) continue;
          node=linked;
        } else if (ref is Json) {
          node=ref;
        } else {
          continue;
        }
        if (identical(node,video) || _encodings.contains(node) ||
            !_ShareSubjects._type(node,'MediaObject') && !_ShareSubjects._type(node,'VideoObject') ||
            node['@id']!=null && _fragment(node['@id'])==null ||
            node['url']!=null && !_thisDocument(node['url']) ||
            node['mainEntityOfPage']!=null && !_pageClaim(node['mainEntityOfPage']) ||
            node['author']!=null || node['creator']!=null || node['publication']!=null ||
            node['isAccessibleForFree']!=true || !_public(node)) continue;
        final parent=node['encodesCreativeWork'];
        if (parent!=null) {
          final linkedVideo=_subject(parent);
          if (linkedVideo!=null) {
            if (!identical(linkedVideo,video)) continue;
          } else {
            final address=_ShareSubjects._identityUrl(parent);
            if (address==null || Uri.tryParse(address)?.hasFragment!=false || !_thisDocument(parent)) continue;
          }
        }
        _encodings.add(node);
      }
    }
  }

  static bool _public(Json item)=>item['offers']==null &&
      (item['requiresSubscription']==null || item['requiresSubscription']==false) &&
      item['regionsAllowed']==null && item['ineligibleRegion']==null &&
      item['eligibleRegion']==null && item['conditionsOfAccess']==null;

  // DateTime.tryParse normalizes invalid days and clock fields. A stale
  // listing must not become current through an overflow such as April 31.
  static final _stamp=RegExp(
      r'^(\d{4})-(\d\d)-(\d\d)[Tt ](?:[01]\d|2[0-3]):[0-5]\d'
      r'(?::[0-5]\d(?:[.,]\d{1,9})?)?(?:[Zz]|[+-](?:(?:0\d|1[0-3]):?[0-5]\d|14:?00))$');
  static DateTime? _instant(Object? value) {
    if (value is! String || value.length>64) return null;
    final stamp=_stamp.firstMatch(value);
    if (stamp==null) return null;
    final year=int.parse(stamp[1]!),month=int.parse(stamp[2]!),day=int.parse(stamp[3]!);
    if (month<1 || month>12 || day<1 || day>DateTime.utc(year,month+1,0).day) return null;
    return DateTime.tryParse(value);
  }

  static _LiveMeSubjects? parse(Uri page,String text) {
    final start=LiveMeLink.parse(page,published:true);
    if (start==null || !start.key.startsWith('v-') || text.length>1048576) return null;
    final info=_LiveMeSubjects(page,start.key);
    return info.inspect(htmlParser.parse(text))?info:null;
  }

  /// An explicit live, free VideoObject is a delivery for an independently
  /// verified broadcast only. No media is collected from the in-app browser.
  ({List<String> hls,List<String> flv,Map<Uri,DateTime> deadlines})? publicMedia(Room room,DateTime now) {
    final data=_live;
    final key=_people.keys.singleOrNull;
    if (data==null || presenter==null || !_videoAuthor || !_original ||
        room.status!=Broadcast.live || room.listingNotice!=null ||
        room.id.source!='liveme' || video!='v-'+room.liveOccurrence ||
        key!=room.id.value && key!='u-'+room.userId ||
        data['isAccessibleForFree']!=true || !_public(data)) return null;
    if (!_primary && (!_thisDocument(data['url']) || data['mainEntityOfPage']!=null)) return null;
    final publication=_publication;
    if (publication==null || !_ShareSubjects._type(publication,'BroadcastEvent') ||
        publication['isLiveBroadcast']!=true || !_public(publication) ||
        publication['isAccessibleForFree']!=null && publication['isAccessibleForFree']!=true) return null;
    DateTime? expires;
    for (final (value,start) in [(publication['startDate'],true),
        (publication['endDate'],false),(publication['expires'],false),(data['expires'],false)]) {
      if (value==null) continue;
      final time=_instant(value);
      if (time==null || !time.isUtc || (start?time.isAfter(now):!time.isAfter(now))) return null;
      // The listing has second precision. A stale page for a reused
      // event ID is not a backup route for a later programme.
      final advertised=room.started;
      if (start && advertised!=null && time.millisecondsSinceEpoch~/1000!=
          advertised.millisecondsSinceEpoch~/1000) return null;
      if (!start && (expires==null || time.isBefore(expires))) expires=time;
    }
    final hls=<String>{},flv=<String>{};
    // Whole-programme dates cap every representation. A delivery's own
    // earlier deadline only applies to that URI, including duplicate paths
    // published with exactly the same query.
    final deadlines=<Uri,DateTime>{};
    final unavailable=<Uri>{};
    var remaining=32;
    for (final representation in [data,..._encodings]) {
      final content=representation['contentUrl'];
      if (content==null) continue;
      final entries=content is List?content:<Object?>[content];
      if (entries.isEmpty) continue;
      if (entries.length>remaining) return null;
      final end=_instant(representation['expires']);
      final stale=representation['expires']!=null && (end==null || !end.isAfter(now));
      remaining-=entries.length;
      final deadline=end!=null && (expires==null || end.isBefore(expires))?end:expires;
      for (final value in entries) {
        final entry=_ShareSubjects._identityUrl(value);
        if (entry==null || entry.length>8192 || entry.contains(RegExp(r'[\x00-\x20\\\x7f]'))) continue;
        final uri=Uri.tryParse(entry);
        if (uri==null || uri.scheme!='https' || uri.userInfo.isNotEmpty || uri.hasPort ||
            uri.hasFragment || !const ['linkv.fun','emolm.com','liveme.com'].any((zone)=>_atHost(uri.host,zone))) {
          continue;
        }
        if (stale) {
          unavailable.add(uri);
          deadlines.remove(uri);
          hls.remove(uri.toString());
          flv.remove(uri.toString());
          continue;
        }
        if (unavailable.contains(uri)) continue;
        final path=uri.path.toLowerCase();
        if (path.endsWith('.m3u8')) {
          hls.add(uri.toString());
        } else if (path.endsWith('.flv')) {
          flv.add(uri.toString());
        } else {
          continue;
        }
        final known=deadlines[uri];
        if (deadline!=null && (known==null || deadline.isBefore(known))) deadlines[uri]=deadline;
      }
    }
    if (hls.isEmpty && flv.isEmpty) return null;
    return (hls:hls.toList(growable:false),flv:flv.toList(growable:false),deadlines:deadlines);
  }
}

extension _LiveMePublicVideo on LiveMe {
  /// Only an explicit attempt to play a live presenter can read the
  /// corresponding public video page. No follow/status polling here.
  Future<List<Line>> _pageMedia(Room live,int version,{void Function()? guard}) async {
    final vid=live.liveOccurrence;
    if (!LiveMe._long.hasMatch(vid) || live.listingNotice!=null ||
        live.status!=Broadcast.live || !LiveMe._long.hasMatch(live.userId)) return const [];
    final source=http;
    final Object reader=source is AccountContext?source.anonymous:source;
    if (reader is! PublicRoomRedirects) return const [];
    final scope=_profileVersion;
    guard?.call();
    final origin=Uri.https(home,'/v/'+vid);
    _LiveMeSubjects? declarations;
    final Uri? owner;
    try {
      owner=await reader.expandedRoomLink(origin,canonicalPage:(page,html) {
        final subject=_LiveMeSubjects.parse(page,html);
        declarations=subject;
        return subject?.presenter;
      }).timeout(const Duration(seconds:2));
    } on Failure catch (error) {
      if (LiveMe._terminalLookup(error)) rethrow;
      return const [];
    } on Exception {
      return const [];
    } finally {
      guard?.call();
      if (_profileVersion!=scope) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
    }
    _checkAssignment(version,live.id.value,live.userId,vid);
    _newerListing(version,live.id.value,live.userId,vid,delivered:live);
    final subject=declarations;
    if (subject==null || owner==null || subject.presenter!=owner) return const [];
    final media=subject.publicMedia(live,DateTime.now().toUtc());
    if (media==null) return const [];
    _confirmShareOwner(vid,null,live);
    return _lines({'videosource':media.flv,'hlsvideosource':media.hls},live.id,
        validityFor:(url) {
          final end=media.deadlines[url];
          return end==null?null:MediaValidity(end,invalidAt:end);
        });
  }
}
