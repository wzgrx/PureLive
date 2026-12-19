part of '../astra_presentation.dart';

/// Scope work to the visible TV page as well as to the selected local profile.
extension _TvMusicCopies on _TvMediaState {
  _ShelfRoom _copyCard(ShelfEntry row,SavedMusicFolder copy) {
    final room=row.room;
    final stamp=ClientWords.of(context,'同步于 {date}',args:{'date':room.name});
    final label=ClientWords.of(context,copy.skipped==0?'{count} 首':'{count} 首 · 跳过 {skipped} 项',
        args:{'count':copy.tracks.length,'skipped':copy.skipped});
    return (room:Room(room.id,title:room.title,name:stamp,cover:room.cover),caption:label,marked:false);
  }

  bool _onMusicPage(MediaFolder page)=>mounted && music && folder==page &&
      page.generation==feed.api.viewerGeneration;

  Future<void> _copyJob(MediaFolder page,String label,
      Future<String> Function(MusicCopies data,bool Function() active,
          void Function(String) status) run) async {
    if (!_onMusicPage(page) || feed.busy || ModalRoute.of(context)?.isCurrent!=true) return;
    final result=await showDialog<String>(context:context,builder:(_)=>_MusicJob(
      title:label,valid:()=>_onMusicPage(page),
      run:(active,report) async {
        final data=await MusicCopies.open(feed.api,store);
        if (!active()) throw const Failure(Problem.cancelled,'收藏夹操作已取消');
        return run(data,active,report);
      },
    ));
    if (!_onMusicPage(page) || result==null) return;
    if (page.view==MediaSection.folders) {
      feed.showSavedFolders();
    } else {
      feed.refresh();
    }
    notice(context,result);
  }

  Future<void> _albumToList() async {
    final page=folder;
    if (page.view!=MediaSection.partsMusic || feed.busy || !_onMusicPage(page)) return;
    final songs=page.entries.where((row)=>row.playable).map((e)=>e.room).toList();
    if (songs.isEmpty || page.totalTracks!=songs.length) {
      notice(context,ClientWords.of(context,'专辑曲目不完整，未导入'));
      return;
    }
    final names=book.lists.toList();
    final pick=await _systemChoice(context,true,ClientWords.of(context,'整张专辑加入歌单'),
        [ClientWords.of(context,'新建歌单'),...names],
        info:ClientWords.of(context,'{count} 首',args:{'count':songs.length}));
    if (pick==null || !mounted || !_onMusicPage(page)) return;
    final name=pick==0?await _TvEditor.of(widget.s).askFor(context,widget.s,
        ClientWords.of(context,'新建歌单'),ClientWords.of(context,'歌单名称'),
        initial:(page.album?.title??page.title).characters.take(64).toString(),limit:64):names[pick-1];
    if (name==null || name.trim().isEmpty || !mounted || !_onMusicPage(page)) return;
    if (pick==0 && names.contains(name.trim())) {
      notice(context,'该歌单已存在，请选择已有歌单');
      return;
    }
    try {
      final count=book.importSongs(name,songs);
      notice(context,count==0?'曲目已在歌单中':'已新增 '+count.toString()+' 首');
      _musicChanged();
    } catch (error) {
      notice(context,error is Failure?error.description:'导入失败，请稍后重试');
    }
  }

  void _favoriteAlbum(Room album) {
    if (!_onMusicPage(folder)) return;
    try {
      if (!book.toggleAlbum(album)) { notice(context,'专辑列表已满或音乐资料已更新');return; }
      _musicChanged();
    } catch (_) {
      notice(context,ClientWords.of(context,'保存失败'));
    }
  }

  Future<void> _syncCopies([String? id]) async {
    final page=folder;
    if (feed.busy || !_onMusicPage(page)) return;
    final title=id==null?'同步全部收藏夹':'同步收藏夹';
    final chosen=await _systemChoice(context,true,ClientWords.of(context,title),
      [ClientWords.of(context,'取消'),ClientWords.of(context,'开始同步')],
      info:ClientWords.of(context,'只保存曲目清单，不下载音频。同步成功后更新本机副本，自建歌单保持不变。'));
    if (chosen!=1 || !_onMusicPage(page)) return;
    await _copyJob(page,title,(data,active,report) async {
      final number=await data.sync(id:id,active:active,progress:(i,total,p,count) {
        if (active()) report(ClientWords.of(context,'收藏夹 {i}/{total} · 第 {page} 页 · 已读取 {count} 首',
          args:{'i':i,'total':total,'page':p,'count':count}));
      });
      return ClientWords.of(context,'已同步 {count} 个收藏夹',args:{'count':number});
    });
  }

  Future<void> _removeCopy(ShelfEntry entry) async {
    final page=folder;
    final data=feed.copies;
    if (data==null || data.folder(entry.argument)==null || feed.busy) return;
    final pick=await _systemChoice(context,true,entry.room.title,
        [ClientWords.of(context,'取消'),ClientWords.of(context,'移除本机副本')],
        info:ClientWords.of(context,'云收藏夹和自建歌单会保留。若它是推荐来源，将恢复平台推荐。'));
    if (pick!=1 || !_onMusicPage(page)) return;
    try {
      data.remove(entry.argument,()=>_onMusicPage(page));
      feed.refresh();
    } catch (e) {
      if (mounted) notice(context,e is Failure?e.description:'移除失败，请刷新后重试');
    }
  }

  Future<void> _sourceChoice({String? select}) async {
    final page=folder;
    if (!_onMusicPage(page) || feed.busy) return;
    try {
      final data=feed.copies??await MusicCopies.open(feed.api,store);
      if (!_onMusicPage(page) || ModalRoute.of(context)?.isCurrent!=true) return;
      if (select==null) {
        final choices=<(String,String)>[
          (MusicCopies.mix,ClientWords.of(context,'平台推荐')),
          (MusicCopies.recent,ClientWords.of(context,'最近播放')),
          for (final item in data.folders)
            (item.id,item.title+' · '+ClientWords.of(context,'{count} 首',args:{'count':item.tracks.length})),
          ('cloud',ClientWords.of(context,'同步其他收藏夹')),
        ];
        final selected=await _systemChoice(context,true,ClientWords.of(context,'选择推荐来源'),
          [for (final pair in choices) pair.$2],
          selected:choices.indexWhere((item)=>item.$1==data.source),
          info:ClientWords.of(context,'收藏夹推荐每日更新。选择已同步的收藏夹后，使用其中的曲目查找相似音乐。'));
        if (!_onMusicPage(page) || selected==null) return;
        select=choices[selected].$1;
        if (select=='cloud') {
          _push(MediaSection.folders,'','云收藏夹');
          return;
        }
      }
      data.choose(select,()=>_onMusicPage(page));
      if (page.view==MediaSection.daily) {
        feed.refresh();
      } else {
        _push(MediaSection.daily,'','每日推荐');
      }
    } catch (e) {
      if (mounted) notice(context,e is Failure?e.description:'推荐来源保存失败');
    }
  }

  Future<void> _changeDaily([Room? selected]) async {
    final page=folder;
    if (!_onMusicPage(page) || page.view!=MediaSection.daily || feed.busy) return;
    final original=page.entries.map((e)=>e.room.id).toList();
    final at=selected==null?-1:original.indexOf(selected.id);
    if (selected!=null && at<0) return;
    await _copyJob(page,selected==null?'换一批':'换一首',(data,active,report) async {
      if (data.source!=feed.copies?.source || selected!=null && !listEquals(
          data.cached.map((e)=>e.id).toList(),original)) {
        throw const Failure(Problem.cancelled,'推荐已更新，请刷新后重试');
      }
      final next=await data.recommend(active:active,refresh:true,replace:selected,
        progress:(i,n)=>report(ClientWords.of(context,'查找相似音乐 · {i}/{total}',args:{'i':i,'total':n})));
      page.last=next[at<0?0:at].id;
      return ClientWords.of(context,'推荐已更新');
    });
  }
}

class _MusicJob extends StatefulWidget {
  const _MusicJob({required this.title,required this.valid,required this.run});
  final String title;
  final bool Function() valid;
  final Future<String> Function(bool Function(),void Function(String)) run;
  @override State<_MusicJob> createState()=>_MusicJobState();
}

class _MusicJobState extends State<_MusicJob> {
  String line='';
  bool failed=false,stopped=false;
  bool active()=>mounted && !stopped && widget.valid() && ModalRoute.of(context)?.isCurrent==true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) unawaited(_work()); });
  }

  Future<void> _work() async {
    try {
      final result=await widget.run(active,(value){
        if (active()) setState(()=>line=value);
      });
      if (!active()) throw const Failure(Problem.cancelled,'收藏夹操作已取消');
      stopped=true;
      Navigator.pop(context,result);
    } catch (error) {
      if (mounted && !stopped) setState(() {
        failed=true;
        line=error is Failure?error.description:'加载失败，请重试';
      });
    }
  }

  @override
  Widget build(BuildContext context)=>Dialog(backgroundColor:_tvPanel,
    child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:460),
      child:SingleChildScrollView(padding:const EdgeInsets.all(22),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text(ClientWords.of(context,widget.title),style:const TextStyle(
              color:_tvInk,fontWeight:FontWeight.w600,fontSize:21)),
          const SizedBox(height:16),
          if (!failed) const LinearProgressIndicator(minHeight:3),
          const SizedBox(height:12),
          Semantics(liveRegion:true,child:Text(line.isEmpty?ClientWords.of(context,'正在加载'):
            failed?ClientWords.of(context,line):line,style:const TextStyle(color:_tvSoft,fontSize:17))),
          const SizedBox(height:16),
          _TvRow(ClientWords.of(context,failed?'关闭':'取消'),(){
            stopped=true;
            Navigator.pop(context);
          },autofocus:true,firstInPane:true),
        ]))));
}
