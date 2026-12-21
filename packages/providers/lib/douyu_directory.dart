part of 'astra_providers.dart';

/// Public cards, creator uploads and keyword searches share the same identity
/// as recordings opened from the live room. No HTML script is evaluated.
extension _DouyuDirectory on ReplayArchive {
  static final _videoKey=RegExp(r'^[a-zA-Z0-9]{8,64}$');
  static final _authorKey=RegExp(r'^[a-zA-Z0-9]{1,64}$');

  Future<String> _douyuAuthor(Room room) async {
    final value=room.id.value;
    // An author selected on a video card already carries the VOD up_id.
    // A live card's userId can be the unrelated numeric owner_uid.
    if (value=='video-'+room.userId && _authorKey.hasMatch(room.userId) && room.userId!='0') {
      return room.userId;
    }
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(value) || value=='0') {
      throw const Failure(Problem.malformed,'请先选择主播');
    }
    // The live route and replay directory must agree on vanity numbers.
    final data=await _douyu._roomDetails(room.id);
    final up=_str(data['up_id']);
    if (!_authorKey.hasMatch(up) || up=='0') throw const Failure(Problem.unavailable,'未取得主播的回放标识');
    return up;
  }

  // Search uses a publication epoch, while creator pages carry the
  // recording's actual start. Never turn "5小时前" or "8-7" into a date.
  static DateTime? _publication(Json row,Object? fallback) {
    for (final value in [row['start_time'],row['create_time'],row['ctime'],
        row['publish_time'],row['publishTimestamp'],fallback]) {
      final parsed=_time(value);
      if (parsed!=null && parsed.year>=2000 && parsed.year<2100) return parsed;
    }
    for (final label in [row['uploadDate'],row['publishTime']]) {
      final match=_calendarDay.firstMatch(_str(label));
      if (match==null) continue;
      final year=int.parse(match[1]!),month=int.parse(match[2]!),day=int.parse(match[3]!);
      final date=DateTime(year,month,day);
      if (date.year==year && date.month==month && date.day==day) return date;
    }
    return null;
  }
  static final _calendarDay=RegExp(r'^(20\d\d)-(\d\d?)-(\d\d?)$');

  Room? _dyCard(Json data,{String owner='',String nickname='',Object? date}) {
    final video=_firstLabel([data['hashId'],data['hash_id'],data['vid']]);
    final who=_firstLabel([data['upId'],data['up_id']]);
    if (!_videoKey.hasMatch(video) || owner.isNotEmpty && who.isNotEmpty && who!=owner) return null;
    final uid=who.isEmpty?owner:who;
    final by=_library.label(_firstLabel([data['owner'],data['nickname'],data['author'],data['author_name']]));
    final text=_library.label(_firstLabel([data['title'],data['name']]));
    final published=_publication(data,date);
    final length=[data['video_duration'],data['duration'],data['video_str_duration'],data['durationData']]
        .map(_DouyuRecordings._length).where((s)=>s.isNotEmpty).firstOrNull;
    return _item('douyu',video,fromArchive:true,author:by.isNotEmpty?by:nickname.isNotEmpty?nickname:'斗鱼',
        creatorId:uid!='0' && _authorKey.hasMatch(uid)?uid:'',
        name:text.isNotEmpty?text:'斗鱼回放 · '+video,
        length:length??'',image:_webUrl(data['cover']??data['video_pic']??data['pic']),
        date:published);
  }

  Future<ReplayBatch> _dyRecommendations() async {
    final body=await get('douyu','v.douyu.com','/');
    // Parse off the UI isolate. Return only immutable room metadata, never
    // the DOM or the transport that supplied it.
    return Isolate.run(()=>_parseRecommendations(body));
  }

  // Only join a video to a creator inside its own unambiguous preview
  // card. Featured links and live-room badges are not VOD author IDs.
  static final _authorLink=RegExp(r'^/author/([a-zA-Z0-9]{1,64})/?$');
  static final _durationLabel=RegExp(r'^\d{1,5}:\d\d(?::\d\d)?$');
  static ({String uid,String name,String length})? _previewDetails(htmlDom.Element link) {
    if (!link.attributes.containsKey('data-preview-cover')) return null;
    var card=link.parent;
    for (var depth=0;card!=null && depth<12;depth++,card=card.parent) {
      if (card.localName!='article') continue;
      if (card.querySelectorAll('a[data-preview-cover]').length!=1) return null;
      final authors=card.querySelectorAll('a[href^="/author/"]');
      if (authors.length!=1) return null;
      final author=authors.single;
      final uid=_authorLink.firstMatch(author.attributes['href']!)?[1];
      if (uid==null || uid=='0') return null;
      final label=author.text.trim();
      final split=label.lastIndexOf(' · ');
      final name=(split<0?label:label.substring(0,split)).trim();
      final duration=link.querySelectorAll('span').map((el)=>el.text.trim())
          .where(_durationLabel.hasMatch).firstOrNull;
      return (uid:uid,name:String.fromCharCodes(name.runes.take(120)),
          length:_DouyuRecordings._length(duration));
    }
    return null;
  }

  static ReplayBatch _parseRecommendations(String body) {
    final doc=htmlParser.parse(body);
    final result=<String,Room>{};
    final origin=Uri.https('v.douyu.com','/');
    for (final anchor in doc.querySelectorAll('a[href]')) {
      final raw=anchor.attributes['href']?.trim()??'';
      if (raw.isEmpty || raw.length>2048) continue;
      final abs=Uri.tryParse(raw);
      if (abs==null) continue;
      final link=origin.resolveUri(abs);
      if (link.host!=origin.host || !const {'http','https'}.contains(link.scheme) ||
          link.hasPort || link.userInfo.isNotEmpty || link.pathSegments.length!=2 ||
          link.pathSegments.first!='show') continue;
      final video=link.pathSegments.last;
      if (!_videoKey.hasMatch(video) || result.containsKey(video)) continue;
      final image=anchor.querySelector('img');
      final caption=[anchor.attributes['aria-label'],anchor.attributes['title'],
          image?.attributes['alt'],anchor.text].whereType<String>()
          .map((v)=>v.trim()).where((v)=>v.isNotEmpty).firstOrNull;
      if (caption==null) continue;
      final thumb=_webUrl(image?.attributes['data-src']??image?.attributes['src']);
      final details=_previewDetails(anchor);
      result[video]=Room(RoomId('replay','douyu:'+video),
          name:details!=null && details.name.isNotEmpty?details.name:'斗鱼',
          userId:details?.uid??'',group:details?.length??'',fromArchive:true,
          title:String.fromCharCodes(caption.replaceAll(RegExp(r'\s+'),' ').runes.take(240)),
          cover:thumb,status:Broadcast.replay);
      if (result.length==100) break;
    }
    if (result.isEmpty && !body.contains('暂无')) {
      throw const Failure(Problem.malformed,'斗鱼推荐列表结构变化');
    }
    return (items:result.values.toList(growable:false),more:false);
  }

  Future<ReplayBatch> _dyBrowse(DouyuListing request,int page) async {
    if (page<1 || page>10000) throw const Failure(Problem.malformed,'回放页码无效');
    final term=request.query.trim(),creator=request.author;
    if (term.isEmpty && creator==null) {
      if (page!=1) return (items:const <Room>[],more:false);
      return _dyRecommendations();
    }
    final author=creator==null?'':request.shelf?.uid??await identity(creator);
    if (term.length>120 || creator!=null && (creator.id.source!='douyu' ||
        !_authorKey.hasMatch(author) || !request.uploads)) {
      throw const Failure(Problem.malformed,'斗鱼视频查询条件无效');
    }
    final size=creator==null?20:10;
    final data=creator==null?
        await payload('douyu','www.douyu.com','/japi/search/api/searchVideo',{
          'kw':term,'page':page.toString(),'pageSize':size.toString(),
          'tabType':request.uploads?'0':'3','filterType':'0',
        }):
        await payload('douyu','v.douyu.com','/wgapi/vod/center/getAuthorVideosByNew',{
          'up_id':author,'page':page.toString(),'limit':size.toString(),'cid2':'0','tag2':'0',
        });
    final raw=data[creator!=null?'videos':request.uploads?'relateVideo':'relateVideotape'];
    if (raw is! List || raw.length>500) throw const Failure(Problem.malformed,'斗鱼视频列表结构变化');
    final total=data[creator==null?'total':'count'];
    final entries=<RoomId,Room>{};
    for (final row in _rows(raw)) {
      final video=_dyCard(row,owner:author,nickname:creator?.name??'');
      if (video!=null) entries.putIfAbsent(video.id,()=>video);
    }
    return (items:entries.values.toList(growable:false),
        more:ReplayArchive._nextPage(page,size,raw.length,total));
  }
}
