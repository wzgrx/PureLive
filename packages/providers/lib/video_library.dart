part of 'astra_providers.dart';

/// Metadata, discussion and account state are fetched separately. A missing
/// account or closed discussion must never disable the play action.
final class _FilmLibrary implements FilmLibrary {
  _FilmLibrary(this.api);
  final _OnDemand api;
  @override int get generation=>api.generation;

  String _key(Object? raw) {
    final id=_str(raw);
    if (!_OnDemand._id.hasMatch(id)) throw const Failure(Problem.malformed,'视频项目编号无效');
    return id;
  }

  @override
  Future<FilmInfo> film(String bvid) async {
    final data=await api.detail(bvid);
    final entry=api._clip(data);
    if (entry==null) throw const Failure(Problem.unavailable,'视频资料不完整');
    final stats=_map(data['stat']);
    final metrics=[
      if (entry.caption.isNotEmpty) entry.caption,
      for (final (field,unit) in const [('view','次播放'),('reply','条评论'),('like','个赞')])
        if (stats[field] is int && _number(stats[field])>=0) _str(stats[field])+unit,
    ];
    final description=_str(data['desc']).trim().replaceAll(RegExp(r'[\x00-\x09\x0b-\x1f]'),'');
    final parts=_ReplayCollections._biliParts(data);
    return FilmInfo(bvid,_key(data['aid']),entry.room,
      String.fromCharCodes(description.runes.take(4000)),metrics.join('   ·   '),parts.length,
      partIds:parts.isEmpty && data['pages']==null?null:Map<int,String>.unmodifiable({
        for (final part in parts.entries) part.key:part.value.cid,
      }));
  }

  @override
  Future<FilmRelation> relation(String bvid) async {
    if (!api.source._valid('bilibili',bvid)) throw const Failure(Problem.malformed,'视频编号无效');
    final state=_map(await api.response('/x/web-interface/archive/relation',{'bvid':bvid},personal:true));
    if (state['like'] is! bool || state['favorite'] is! bool || state['coin'] is! int) {
      throw const Failure(Problem.unavailable,'互动状态暂未返回');
    }
    return (liked:state['like']==true,saved:state['favorite']==true,coins:_number(state['coin']));
  }

  @override
  Future<List<FilmCollection>> collections(String aid) async {
    final viewer=generation;
    final id=_key(aid);
    final owner=await api._member();
    if (viewer!=generation) throw const Failure(Problem.cancelled,'账号已变更');
    final result=_map(await api.response('/x/v3/fav/folder/created/list-all',
      {'up_mid':owner,'type':'2','rid':id},personal:true));
    final folders=<String,FilmCollection>{};
    for (final row in _rows(result['list']).take(500)) {
      final key=_str(row['id']),title=api.label(row['title']);
      if (!_OnDemand._id.hasMatch(key) || title.isEmpty || !const {0,1}.contains(row['fav_state'])) continue;
      folders[key]=(id:key,title:title,contains:row['fav_state']==1);
    }
    if (folders.isEmpty && _number(result['count'])>0) {
      throw const Failure(Problem.unavailable,'平台未提供当前收藏状态');
    }
    return List.unmodifiable(folders.values);
  }

  @override
  Future<Discussion> discussion(String aid,{bool hot=true,int page=1,String? root}) async {
    if (page<1 || page>100) throw const Failure(Problem.malformed,'评论页码超出范围');
    final data=_map(await api.response(root==null?'/x/v2/reply':'/x/v2/reply/reply',{
      'type':'1','oid':_key(aid),'pn':page.toString(),'ps':'20',
      if (root!=null) 'root':_key(root) else 'sort':hot?'2':'0',
    }));
    final comments=<String,FilmComment>{};
    void add(Json row,{bool pinned=false}) {
      final id=_str(row['rpid_str']??row['rpid']);
      if (!_OnDemand._id.hasMatch(id) || comments.containsKey(id)) return;
      final author=api.label(_map(row['member'])['uname']);
      final text=_str(_map(row['content'])['message']).trim();
      if (text.isEmpty) return;
      comments[id]=(id:id,author:author.isEmpty?'用户':author,
        content:String.fromCharCodes(text.runes.take(4000)),time:_time(row['ctime']),
        likes:_number(row['like']),replies:_number(row['rcount']),pinned:pinned,liked:row['action']==1);
    }
    if (root==null && page==1) {
      for (final row in _rows(data['top_replies']).take(5)) { add(row,pinned:true); }
      final top=_map(data['top']);
      for (final key in const ['upper','admin','vote']) { add(_map(top[key]),pinned:true); }
      add(_map(_map(data['upper'])['top']),pinned:true);
    }
    final list=_rows(data['replies']);
    for (final item in list.take(60)) { add(item); }
    final meta=_map(data['page']);
    final total=_number(meta['count']),size=_number(meta['size']);
    final more=page<100 && list.isNotEmpty &&
        (total>0?page*(size>0?size:20)<total:list.length>=20);
    return (rows:List<FilmComment>.unmodifiable(comments.values),next:more?page+1:null);
  }

  @override
  Future<void> change(FilmAction action,String subject,int viewer,{String target=''}) async {
    final channel=api._client;
    if (channel is! FilmCommands) throw const Failure(Problem.login,'请先登录哔哩哔哩');
    if (viewer!=generation) throw const Failure(Problem.cancelled,'账号已切换，请重新打开');
    await (channel as FilmCommands).performFilmAction(action,_key(subject),target,viewer);
  }
}
