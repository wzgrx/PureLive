part of 'astra_providers.dart';

/// A public video page may identify an owner even when the current
/// recommendation pages do not include the room. Never infer ownership
/// from the page title, recommended videos, or arbitrary profile links.
final class _LiveMeSubjects extends _ShareSubjects {
  _LiveMeSubjects(super.source,this.video);
  final String video;
  final _people=<String,Uri>{};
  var _original=false,_byline=false,_count=0;
  Json? _live;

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
    if (author) _byline=true;
    _people[target.key]=target.page;
    if (_people.length>1) _invalid=true;
  }

  Uri? get presenter=>_invalid || _byline && !_original?null:_people.values.singleOrNull;

  @override
  void _entity(Json entity) {
    final isVideo=_ShareSubjects._type(entity,'VideoObject');
    if (isVideo && _thisDocument(entity['mainEntityOfPage'])) _original=true;
    super._entity(entity);
    if (!isVideo || _invalid) return;
    // A second possible player on the same page is ambiguous even when
    // both nodes share an author. It can still identify that presenter.
    _live=_live==null?entity:const <String,Object?>{};
  }

  static _LiveMeSubjects? parse(Uri page,String text) {
    final start=LiveMeLink.parse(page,published:true);
    if (start==null || !start.key.startsWith('v-') || text.length>1048576) return null;
    final info=_LiveMeSubjects(page,start.key);
    return info.inspect(htmlParser.parse(text))?info:null;
  }

  /// An explicit live, free VideoObject is a delivery for an independently
  /// verified broadcast only. No media is collected from the in-app browser.
  Uri? publicMedia(Room room,DateTime now) {
    final data=_live;
    final key=_people.keys.singleOrNull;
    if (data==null || presenter==null || !_byline || !_original ||
        room.status!=Broadcast.live || room.listingNotice!=null ||
        room.id.source!='liveme' || video!='v-'+room.liveOccurrence ||
        key!=room.id.value && key!='u-'+room.userId ||
        data['isAccessibleForFree']!=true || data['offers']!=null ||
        data['requiresSubscription']!=null && data['requiresSubscription']!=false) return null;
    if (!_thisDocument(data['mainEntityOfPage']) && !_thisDocument(data['url'])) return null;
    final publication=data['publication'];
    if (publication is! Json || !_ShareSubjects._type(publication,'BroadcastEvent') ||
        publication['isLiveBroadcast']!=true || publication['offers']!=null ||
        publication['isAccessibleForFree']!=null && publication['isAccessibleForFree']!=true ||
        publication['requiresSubscription']!=null && publication['requiresSubscription']!=false) return null;
    for (final (value,start) in [(publication['startDate'],true),
        (publication['endDate'],false),(data['expires'],false)]) {
      if (value==null) continue;
      if (value is! String || value.length>64) return null;
      final time=DateTime.tryParse(value);
      if (time==null || !time.isUtc || (start?time.isAfter(now):!time.isAfter(now))) return null;
    }
    final content=data['contentUrl'];
    if (content is! String || content.length>8192 || content.contains(RegExp(r'[\x00-\x20\\\x7f]'))) return null;
    final uri=Uri.tryParse(content);
    if (uri==null || uri.scheme!='https' || uri.userInfo.isNotEmpty || uri.hasPort ||
        uri.hasFragment || !const ['linkv.fun','emolm.com','liveme.com'].any((zone)=>_atHost(uri.host,zone))) {
      return null;
    }
    final path=uri.path.toLowerCase();
    return path.endsWith('.m3u8') || path.endsWith('.flv')?uri:null;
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
      if (_terminalLookup(error)) rethrow;
      return const [];
    } on Exception {
      return const [];
    }
    guard?.call();
    if (_profileVersion!=scope) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
    _checkAssignment(version,live.id.value,live.userId,vid);
    _newerListing(version,live.id.value,live.userId,vid,delivered:live);
    final subject=declarations;
    if (subject==null || owner==null || subject.presenter!=owner) return const [];
    final media=subject.publicMedia(live,DateTime.now().toUtc());
    if (media==null) return const [];
    _confirmShareOwner(vid,null,live);
    final field=media.path.toLowerCase().endsWith('.flv')?'videosource':'hlsvideosource';
    return _lines({field:media.toString()},live.id);
  }
}
