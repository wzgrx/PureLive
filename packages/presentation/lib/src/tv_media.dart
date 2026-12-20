part of '../astra_presentation.dart';

typedef _TabChoice=(MediaSection,String,String);

class _TvMedia extends StatefulWidget {
  const _TvMedia(this.s,this.pane,this.open,this.onMenu,this.focus,{super.key,this.deck});
  final Services s;
  final _TvPane pane;
  final Future<void> Function(Room room,{Iterable<Room>? origin,ValueChanged<VideoChapter>? onVideoEnded}) open;
  final VoidCallback onMenu;
  final FocusNode focus;
  final _MusicDeck? deck;
  @override
  State<_TvMedia> createState()=>_TvMediaState();
}

class _TvMediaState extends State<_TvMedia> {
  _MusicDeck? get deck=>widget.deck;
  PlaylistBook get book=>deck!.book;
  Library get store=>widget.s.library;
  bool get music=>deck!=null;
  bool get search=>widget.pane==_TvPane.videoSearch || widget.pane==_TvPane.musicSearch;
  final shelf=GlobalKey<_TvShelfState>();
  final full=GlobalKey<_MusicScreenState>();
  final input=FocusNode(debugLabel:'电视媒体搜索');
  final query=TextEditingController();
  late MediaBrowser feed;
  MediaFolder get folder=>feed.folder;
  int _generation=0;
  // The focus node lives across many searches. Each editor opening must
  // have a separate remote destination, even on the same media shelf.
  static int _nextEditor=0;
  int _editId=0;
  bool _typing=false,_importing=false;
  int get _inputLimit=>_importing?512:128;
  String get _recentKey=>music?'tv.music.queries':'tv.video.queries';
  Map<String,VideoBookmark>? _videoMarks,_byEpisode;
  void _forgetVideoMarks() {
    _videoMarks=null;
    _byEpisode=null;
  }
  Map<String,VideoBookmark> get _marks=>_videoMarks??=VideoBookmark.read(store.preference(VideoBookmark.key));

  _ShelfRoom _historyCard(ShelfEntry entry) {
    final record=entry.cloud!;
    final room=entry.room;
    final time=record.viewedSeconds>0?
        DateTime.fromMillisecondsSinceEpoch(record.viewedSeconds*1000).toLocal():null;
    final badge=record.finished?ClientWords.of(context,'已看完'):
        record.positionSeconds>0 && record.bookmark!=null?
          ClientWords.of(context,'看到 {time}',args:{'time':_duration(Duration(seconds:record.positionSeconds))}):
        record.season?ClientWords.of(context,'剧集'):
        !music && _needsPartChoice(entry)?ClientWords.of(context,'选择分集'):'P'+record.page.toString();
    final byline=[
      if (time!=null) time.toString().substring(0,16),
      if (room.name.isNotEmpty) record.season && room.name=='剧集'?
          ClientWords.of(context,'剧集'):room.name,
    ].join(' · ');
    // Display metadata never replaces the canonical room used for playback.
    return (room:Room(room.id,name:byline,title:room.title,cover:room.cover,avatar:room.avatar,
        userId:room.userId,group:room.group,status:room.status),caption:badge,
        marked:music && deck?.playing==true && TrackId.convert(room,audio:true)?.id==book.current?.id);
  }

  VideoBookmark? _progressFor(ShelfEntry row) {
    if (music) return null;
    if (row.cloud!=null) return row.cloud!.bookmark;
    if (folder.history!=null) {
      final point=folder.history!.bookmark;
      return point!=null && folder.matchesProgress(row,point)?point:null;
    }
    if (row.target==MediaSection.season) return _marks['ss'+row.argument];
    final room=row.room;
    if (room.id.source!='replay') return null;
    if (room.id.value.startsWith('episode:')) {
      final key=room.id.value.substring(8).split('~s').first;
      if (folder.view==MediaSection.season) {
        final season=_marks['ss'+folder.query];
        return season!=null && folder.matchesProgress(row,season)?season:null;
      }
      final index=_byEpisode??={for (final mark in _marks.values) if (mark.season) mark.episode:mark};
      final found=index[key];
      return found!=null && (row.contentId.isEmpty || row.contentId==found.cid)?found:null;
    }
    final track=TrackId.parse(room);
    if (track==null) return null;
    final mark=_marks[track.$1];
    if (mark==null) return null;
    if (folder.view==MediaSection.parts) return folder.matchesProgress(row,mark)?mark:null;
    if (folder.view==MediaSection.local && mark.page!=track.$2) return null;
    return mark;
  }
  MediaSection _scope=MediaSection.videos;
  RoomId? _wordFocus;
  bool get _home=>search && !feed.nested && folder.view==MediaSection.trending;
  bool _validWord(String word)=>word.isNotEmpty && word.length<=128 &&
      !word.contains(RegExp(r'[\x00-\x1f\x7f]')) && !word.contains('://') &&
      widget.s.extractLinks(word).isEmpty;

  List<String> _uniqueWords(Iterable<String> values) {
    final seen=<String>{};
    return [for (final word in values.map((w)=>w.trim()))
      if (_validWord(word) && seen.add(word.toLowerCase())) word];
  }
  List<String> get _recent {
    final raw=store.preference(_recentKey);
    return raw is List?_uniqueWords(raw.whereType<String>().take(80)).take(music?15:20).toList():[];
  }

  bool _remember(List<String> values) {
    try {
      store.setPreference(_recentKey,_uniqueWords(values).take(music?15:20).toList());
      return true;
    } catch (_) {
      notice(context,ClientWords.of(context,'搜索历史保存失败'));
      return false;
    }
  }

  List<_ShelfRoom> _wordRows(List<String> recent,List<String> hot) {
    final rows=<_ShelfRoom>[];
    final history=recent.map((word)=>word.toLowerCase()).toSet();
    for (final word in _uniqueWords([...recent,...hot])) {
      final folded=word.toLowerCase();
      final saved=history.contains(folded);
      rows.add((room:Room(RoomId('query',folded),title:word,
          name:ClientWords.of(context,saved?'最近搜索':'热搜')),caption:'',marked:saved));
    }
    return rows;
  }

  Future<void> _wordOptions(Room room) async {
    final at=folder;
    final saved=_recent.contains(room.title);
    final action=await _shelfOptions(context,room,[
      ClientWords.of(context,'搜索'),ClientWords.of(context,'编辑搜索词'),
      if (saved) ClientWords.of(context,'删除这条记录'),
    ]);
    if (!mounted || at!=folder || !_home || action==null) return;
    if (action==0) {
      _submit(room.title);
    } else if (action==1) {
      _keyboard(initial:room.title);
    } else if (action==2 && saved) {
      if (_remember(_recent.where((e)=>e!=room.title).toList())) {
        setState(()=>_wordFocus=null);
      }
    }
  }

  List<_TabChoice> get tabs=>switch(widget.pane) {
    _TvPane.videoSearch=>const [
      (MediaSection.videos,'','视频'),(MediaSection.users,'','用户'),
      (MediaSection.anime,'','番剧'),(MediaSection.movies,'','影视')],
    _TvPane.videoMine=>const [
      (MediaSection.local,'','本机历史'),(MediaSection.following,'','关注'),
      (MediaSection.later,'','稍后再看'),(MediaSection.folders,'','收藏夹'),
      (MediaSection.onlineHistory,'','云历史'),(MediaSection.animeList,'','追番'),(MediaSection.dramaList,'','追剧')],
    _TvPane.videoHome=>const [
      (MediaSection.popular,'','热门'),(MediaSection.recommended,'','推荐'),(MediaSection.dynamics,'','动态')],
    _TvPane.videoAreas=>[for(final item in _categories.entries) (MediaSection.charts,item.key,item.value)],
    _TvPane.videoCinema=>const [
      (MediaSection.cinema,'1','番剧'),(MediaSection.cinema,'4','国创'),(MediaSection.cinema,'2','电影'),
      (MediaSection.cinema,'5','电视剧'),(MediaSection.cinema,'3','纪录片'),(MediaSection.cinema,'7','综艺')],
    _TvPane.musicNow=>const [(MediaSection.queue,'','播放队列'),(MediaSection.recent,'','最近播放')],
    _TvPane.musicSearch=>const [(MediaSection.videos,'','歌曲和专辑'),(MediaSection.users,'','歌手')],
    _TvPane.musicPlaylists=>const [
      (MediaSection.playlists,'','自建歌单'),(MediaSection.likes,'','喜欢的音乐'),
      (MediaSection.folders,'','云收藏夹'),(MediaSection.savedFolders,'','已同步')],
    _TvPane.musicDiscover=>const [
      (MediaSection.daily,'','每日推荐'),(MediaSection.artistUpdates,'','歌手动态'),
      (MediaSection.dynamics,'','账号动态'),(MediaSection.charts,'3','音乐排行')],
    _TvPane.musicMine=>const [
      (MediaSection.likes,'','喜欢'),(MediaSection.artists,'','关注歌手'),
      (MediaSection.albums,'','收藏的专辑'),(MediaSection.recent,'','最近播放'),
      (MediaSection.following,'','账号关注'),(MediaSection.folders,'','云收藏夹'),
      (MediaSection.savedFolders,'','已同步'),(MediaSection.onlineHistory,'archive','云端记录')],
    _=>throw StateError('非点播页面'),
  };
  Map<String,String> _categories=const {'':'热门','3':'音乐','1':'动画','4':'游戏','36':'知识','160':'生活'};
  @override
  void initState(){
    super.initState();
    _reset();
  }
  @override
  void didUpdateWidget(_TvMedia old) {
    super.didUpdateWidget(old);
    if (widget.pane!=old.pane || widget.deck!=old.deck || !identical(old.s.library,store) ||
        !identical(old.s.catalog,widget.s.catalog)) {
      old.deck?.removeListener(_musicChanged);
      feed.dispose();
      _reset();
    }
  }
  void _reset() {
    _forgetVideoMarks();
    _generation++;
    _scope=MediaSection.videos;
    _wordFocus=null;
    _typing=false;
    _importing=false;
    query.clear();
    deck?.addListener(_musicChanged);
    if (deck!=null) WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ModalRoute.of(context)?.isCurrent==true &&
          WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed) deck?.resumeOnEntry();
    });
    final api=widget.s.catalog.lookup('replay',Capability.replay) as OnDemandSource;
    feed=MediaBrowser(api,store,(){
      if (!mounted) return;
      if (!music) _forgetVideoMarks();
      if (widget.pane==_TvPane.videoAreas && folder.categories.length>1) {
        _categories=folder.categories;
      }
      setState((){});
    },music:deck?.book);
    if (search) { _showWords(); } else { _choose(tabs.first); }
  }

  void _musicChanged() {
    if (!mounted) return;
    if (const {MediaSection.queue,MediaSection.recent,MediaSection.likes,MediaSection.playlists,
        MediaSection.playlist,MediaSection.artists,MediaSection.albums}.contains(folder.view)) {
      unawaited(feed.load());
    } else {
      setState((){});
    }
  }

  @override
  void dispose() {
    _generation++;
    widget.deck?.removeListener(_musicChanged);
    query.dispose();
    input.dispose();
    feed.dispose();
    super.dispose();
  }

  void _showWords() {
    if (_typing) back();
    query.clear();
    unawaited(feed.show(MediaSection.trending,query:music?'music':'video',
        title:widget.pane.title,restore:_wordFocus));
  }

  void _choose(_TabChoice option) {
    if (search) {
      _scope=option.$1;
      if (_typing) back();
      if (query.text.trim().isEmpty) {
        if (_home && folder.generation==feed.api.viewerGeneration) {
          setState((){});
        } else {
          _showWords();
        }
        return;
      }
    }
    final term=search?query.text.trim():option.$2;
    unawaited(feed.show(option.$1,query:term,title:widget.pane.title));
  }

  void _push(MediaSection type,String arg,String title,{CloudWatch? history}) {
    unawaited(feed.show(type,query:arg,title:title,push:true,history:history));
  }

  bool back() {
    if (_typing) {
      query.text=_importing || _home?'':folder.query;
      _importing=false;
      setState(()=>_typing=false);
      widget.focus.requestFocus();
      return true;
    }
    if (feed.busy && folder.view==MediaSection.daily && feed.progress!=null) {
      feed.cancelLoading();
      return true;
    }
    if (feed.back()) return true;
    if (search && !_home) {
      _showWords();
      return true;
    }
    return false;
  }

  Future<void> _phoneSearch() async {
    final generation=_generation;
    try {
      final raw=await widget.s.receiveText(context);
      if(!mounted || generation!=_generation || !search || raw==null) return;
      final term=raw.replaceAll(RegExp(r'[\r\n]+'),' ').trim();
      if(term.length>128 || term.contains('://') || widget.s.extractLinks(term).isNotEmpty) {
        notice(context,'请输入 128 字以内的搜索词，直播链接请使用直播搜索');
        return;
      }
      if(term.isNotEmpty) _submit(term);
    } catch (_) {
      if(mounted) notice(context,'手机输入已中断，请重新连接');
    }
  }

  void _clearQueries() async {
    final generation=_generation;
    final n=await _systemChoice(context,true,ClientWords.of(context,
        music?'清空音乐搜索历史？':'清空视频搜索历史？'),
        [ClientWords.of(context,'取消'),ClientWords.of(context,'清空')],
        info:ClientWords.of(context,'只清空当前分类，不影响直播搜索与播放记录。'));
    if(mounted && generation==_generation && n==1) {
      if (_remember([])) setState(()=>_wordFocus=null);
    }
  }

  void _keyboard({bool importing=false,String? initial}) async {
    if(!importing && widget.s.operatingSystem=='android') {
      final generation=_generation;
      final word=await _TvEditor.of(widget.s).askFor(context,widget.s,
          music?'搜索音乐':'搜索视频','请输入关键词',initial:initial??query.text,limit:128,share:true);
      if(!mounted || generation!=_generation || !search) return;
      widget.focus.requestFocus();
      if(word!=null && word.isNotEmpty) _submit(word);
      return;
    }
    _editId=++_nextEditor;
    _importing=importing;
    if (importing) query.clear();
    if (initial!=null) query.text=initial;
    setState(()=>_typing=true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _typing) input.requestFocus();
    });
  }

  bool receive(int id,String value) {
    if (!(search || _importing) || !_typing || !input.hasFocus || _editId!=id ||
        value.length>_inputLimit || value.contains(RegExp(r'[\r\n]'))) return false;
    query.value=TextEditingValue(text:value,selection:TextSelection.collapsed(offset:value.length));
    return true;
  }

  void _submit([String? selected]) {
    final word=(selected??query.text).trim();
    if (_importing) {
      if (!music || word.isEmpty || deck==null) return;
      if (word.length>_inputLimit) { notice(context,'分享文字过长，请仅粘贴链接');return; }
      back();
      unawaited(_externalList(context,deck!,word));
      return;
    }
    if (!search || word.isEmpty) return;
    if (!_validWord(word)) {
      notice(context,'请输入 128 字以内的搜索词，直播链接请使用直播搜索');
      return;
    }
    query.text=word;
    _wordFocus=RoomId('query',word.toLowerCase());
    _remember([word,..._recent]);
    final page=tabs.where((entry)=>entry.$1==_scope).firstOrNull??tabs.first;
    setState(()=>_typing=false);
    widget.focus.requestFocus();
    _choose(page);
  }

  void _more() {
    if (!feed.busy && folder.next!=null && folder.problem==null) unawaited(feed.load(more:true));
  }

  VideoBookmark? _resumeFor(ShelfEntry row) {
    final mark=_progressFor(row);
    if (mark==null || !mark.resumable) return null;
    if (folder.view==MediaSection.season || folder.view==MediaSection.parts) {
      if (!folder.matchesProgress(row,mark)) return null;
      final page=TrackId.parse(row.room)?.$2??folder.entries.toList().indexOf(row)+1;
      return page>0?mark.atPage(page):null;
    }
    return mark;
  }

  Room _restartVideo(ShelfEntry row,VideoBookmark? mark) {
    // An explicit part has precedence over an older archive-wide position.
    // A cloud history row may also be complete or shorter than five seconds.
    final source=mark??row.cloud?.opening;
    return (source?.resume(row.room)??row.room).videoAtStart();
  }

  // An archive with no usable content id can still be browsed or removed.
  // Do not silently play whatever now occupies its old page number.
  bool _needsPartChoice(ShelfEntry entry) {
    final history=entry.cloud;
    return history!=null && !history.season && history.opening==null;
  }

  void _openRoom(Room room) {
    if (folder.generation!=feed.api.viewerGeneration) { _choose(tabs.first);return; }
    if (_home) { _submit(room.title);return; }
    final row=folder[room.id];
    if (row==null) return;
    room=row.room;
    folder.last=room.id;
    if (row.target case final page?) {
      _push(page,row.argument,room.title,history:row.cloud);
      return;
    }
    if (music) {
      if (TrackId.parse(room)==null) { notice(context,'此条目没有可播放的音乐分集');return; }
      try {
        if (folder.view==MediaSection.queue) {
          if (!book.jump(room)) { notice(context,ClientWords.of(context,'音乐资料已更新，请重新选择'));return; }
        } else {
          final visible=folder.entries.where((e)=>e.playable).map((e)=>e.room).toList();
          book.start(visible,room);
        }
      } catch (error) {
        notice(context,error is Failure?error.description:'保存播放队列失败');
        return;
      }
      unawaited(deck!.play());
      unawaited(_player());
    } else {
      if (_needsPartChoice(row)) {
        _push(MediaSection.parts,row.cloud!.series,room.title,history:row.cloud);
        return;
      }
      final progress=room.id.value.contains('~s')?null:_resumeFor(row);
      final cloud=row.cloud!=null || folder.history!=null;
      unawaited(_showVideo(progress?.resume(room)??(cloud?_restartVideo(row,null):room)));
    }
  }

  Future<void> _showVideo(Room room) async {
    final item=folder;
    final series=item.history?.series;
    if (item.generation!=feed.api.viewerGeneration) { _choose(tabs.first);return; }
    final mark=room.videoResume;
    // A detail sheet or remote focus can remain open while another window
    // advances or clears the library. Recheck only on a local resume action.
    if (mark!=null && mark.resumable && series==null && item.view!=MediaSection.onlineHistory) {
      _forgetVideoMarks();
      if (!mark.samePosition(_marks[mark.series])) {
        setState((){});
        notice(context,'本机视频进度已变化，请重新确认');
        return;
      }
    }
    if (series!=null) _forgetVideoMarks();
    final before=series==null?null:_marks[series];
    await widget.open(room,origin:item.entries.where((e)=>e.playable).map((e)=>e.room),
        onVideoEnded:series==null?null:item.completedEpisode);
    if (!mounted || item!=folder) return;
    setState((){
      _forgetVideoMarks();
      // The cloud mark selects an initial episode. Once playback has written
      // a new bookmark, returning to this folder must show the new position.
      if (series!=null) {
        final after=_marks[series];
        if (before==null?after!=null:!before.samePosition(after)) item.consumeHistory();
      }
    });
    if (item.view==MediaSection.local || item.generation!=feed.api.viewerGeneration) feed.refresh();
    widget.focus.requestFocus();
  }

  Future<void> _player() async {
    final player=deck;
    if (player==null || player.book.current==null) {
      notice(context,'请先在音乐搜索或歌单中选择一首歌');
      return;
    }
    if (full.currentState!=null || ModalRoute.of(context)?.isCurrent!=true) return;
    await Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>_MusicScreen(player,key:full)));
    if (mounted) widget.focus.requestFocus();
  }

  Future<void> _create({Room? item}) async {
    final generation=_generation;
    final title=await _TvEditor.of(widget.s).askFor(context,widget.s,'新建歌单','歌单名称，最多 64 个字',limit:64);
    if (!mounted || generation!=_generation || title==null) return;
    try {
      if (book.lists.contains(title.trim()) ||
          !(item==null?book.create(title):book.importSongs(title,[item])>0)) {
        notice(context,'检查名称是否为空、过长或重复');
        return;
      }
      _musicChanged();
    } catch (error) {
      notice(context,error is Failure?error.description:'歌单保存失败，请稍后重试');
    }
  }

  Future<void> _addToPlaylist(Room item) async {
    final lists=book.lists.toList(),generation=_generation;
    final choice=await _systemChoice(context,true,'添加到歌单',['新建歌单',...lists]);
    if (!mounted || choice==null || generation!=_generation) return;
    if (choice==0) {
      await _create(item:item);
    } else {
      try {
        final target=lists[choice-1];
        if (!book.lists.contains(target)) {notice(context,'歌单已更新，请重新选择');return;}
        final count=book.add(target,[item]);
        notice(context,count==0?'曲目已在歌单中':'已添加到 '+target);
        if (count>0) _musicChanged();
      } catch (error) {
        notice(context,error is Failure?error.description:'歌单保存失败，请稍后重试');
      }
    }
  }

  Future<void> _importMusicFolder(ShelfEntry entry) async {
    final current=folder,source=feed.api;
    bool valid()=>this._onMusicPage(current) && ModalRoute.of(context)?.isCurrent==true;
    final title=entry.room.title.trim().characters.take(64).toString();
    final destination=await _TvEditor.of(widget.s).askFor(context,widget.s,
        '将收藏夹导入本机歌单','歌单名称',initial:title,limit:64);
    if (!mounted || destination==null || destination.trim().isEmpty || !valid()) return;
    final tracks=<Room>[];
    try {
      if (entry.target==MediaSection.savedFolder) {
        final copy=feed.copies?.folder(entry.argument);
        if (copy==null) throw const Failure(Problem.cancelled,'本机副本已移除');
        tracks.addAll(copy.tracks);
      } else {
        String? cursor;
        final visited=<String?>{};
        var received=0;
        do {
          if (!visited.add(cursor) || visited.length>150) {
            throw const Failure(Problem.malformed,'收藏夹分页异常，未导入');
          }
          final data=await source.shelf(MediaSection.folder,argument:entry.argument,cursor:cursor);
          if (!valid()) return;
          received+=data.rawCount??data.items.length;
          tracks.addAll(data.items.where((row)=>row.playable).map((row)=>row.room));
          cursor=data.next;
          if (tracks.length>1000) throw const Failure(Problem.unavailable,'歌单最多容纳 1000 首，未导入');
        } while (cursor!=null);
        if (entry.reportedCount!=null && received!=entry.reportedCount) {
          throw const Failure(Problem.malformed,'收藏夹数量已变化，未导入');
        }
      }
      if (!mounted || !valid()) return;
      if (tracks.isEmpty) { notice(context,'没有可导入的曲目');return; }
      final count=book.importSongs(destination,tracks);
      notice(context,count==0?'曲目已在歌单中':'已新增 '+count.toString()+' 首');
      _musicChanged();
    } catch (error) {
      if (mounted && valid()) notice(context,error is Failure?error.description:'导入失败，请稍后重试');
    }
  }

  Future<void> _sortAuthor() async {
    final at=folder;
    final options=UploadSort.values;
    final selected=await _systemChoice(context,true,'作品排序',
      [for (final sort in options) sort.title],selected:at.sort.index);
    if (!mounted || selected==null || folder!=at || at.generation!=feed.api.viewerGeneration) return;
    feed.sortUploads(options[selected]);
  }

  Future<void> _details(Room room) async {
    final at=folder;
    final key=TrackId.parse(room);
    final entry=at[room.id];
    if (key==null || entry==null) return;
    final affected=<MediaSection>{};
    final source=feed.api.films;
    void changed(FilmAction action) {
      if (action==FilmAction.save || action==FilmAction.unsave) {
        affected.addAll([MediaSection.folder,MediaSection.folders]);
      } else if (action==FilmAction.later || action==FilmAction.removeLater) {
        affected.add(MediaSection.later);
      }
    }
    final result=await Navigator.push<_FilmResult>(context,MaterialPageRoute<_FilmResult>(
      builder:(_)=>_FilmPage(widget.s,source,at.generation,entry.room,
        progress:_resumeFor(entry)??entry.cloud?.opening,choosePart:_needsPartChoice(entry),
        inLater:at.view==MediaSection.later,onChanged:changed)));
    if (!mounted || folder!=at) return;
    widget.focus.requestFocus();
    if (at.generation!=feed.api.viewerGeneration) { _choose(tabs.first);return; }
    if (result?.destination==_FilmDestination.play) {
      final chosen=result!.clip;
      final cloud=entry.cloud!=null || at.history!=null;
      await _showVideo(chosen.hasVideoPosition?chosen:cloud?_restartVideo(entry,null):entry.room);
      if (mounted && folder==at && affected.isNotEmpty) feed.edited(at,affected);
      return;
    }
    if (affected.isNotEmpty) feed.edited(at,affected);
    if (result==null) return;
    switch(result.destination) {
      case _FilmDestination.play: return;
      case _FilmDestination.parts: _push(MediaSection.parts,key.$1,result.clip.title,history:entry.cloud??at.history);
      case _FilmDestination.related: _push(MediaSection.related,key.$1,'相关推荐');
      case _FilmDestination.author: _push(MediaSection.author,result.clip.userId,result.clip.name);
      case _FilmDestination.account: await _accounts();
    }
  }

  String? _removal(MediaFolder at,ShelfEntry row) {
    if (music && at.view!=MediaSection.onlineHistory) return null;
    return switch(at.view) {
      MediaSection.local=>'从本机历史移除',
      MediaSection.following when row.target==MediaSection.author=>'取消关注创作者',
      MediaSection.animeList when row.target==MediaSection.season=>'取消追番',
      MediaSection.dramaList when row.target==MediaSection.season=>'取消追剧',
      MediaSection.onlineHistory when row.cloud!=null=>'从云历史移除',
      MediaSection.folder when TrackId.parse(row.room)!=null=>'移出此收藏夹',
      MediaSection.later when TrackId.parse(row.room)!=null=>'移出稍后再看',
      _=>null,
    };
  }

  bool _managing=false;
  Future<void> _manageVideo(MediaFolder at,ShelfEntry row,String verb) async {
    if (_managing || at!=folder || at.generation!=feed.api.viewerGeneration) return;
    _managing=true;
    final api=feed.api.films,room=row.room;
    final name=_primaryRoomLabel(room);
    bool valid()=>mounted && at==folder && at.generation==api.generation &&
        ModalRoute.of(context)?.isCurrent==true;
    try {
      if (at.view==MediaSection.local && verb=='从本机历史移除') {
        final confirm=await _systemChoice(context,true,'从本机历史移除《'+name+'》？',['取消','移除记录'],
            info:'只移除这条本机观看记录，保留原视频、云历史和收藏。');
        if (confirm!=1 || !valid()) return;
        (store as WatchJournal).removeRecent(room.id);
        feed.edited(at,{MediaSection.local},remove:room.id);
        return;
      }
      final action=switch(verb) {
        '加入稍后再看'=>FilmAction.later,'移出稍后再看'=>FilmAction.removeLater,
        '从云历史移除'=>row.cloud?.season==true?FilmAction.forgetSeason:FilmAction.forget,
        '移出此收藏夹'=>FilmAction.unsave,
        '取消追番' || '取消追剧'=>FilmAction.unsubscribe,
        '取消关注创作者'=>FilmAction.unfollow,
        '关注创作者'=>FilmAction.follow,
        '追番或追剧'=>FilmAction.subscribe,
        _=>null,
      };
      if (action==null) return;
      final String subject;
      if (action==FilmAction.forget || action==FilmAction.forgetSeason) {
        final watch=row.cloud;
        if (at.view!=MediaSection.onlineHistory || watch==null || at[room.id]!=row) return;
        subject=watch.subject;
      } else if (row.target==MediaSection.author || row.target==MediaSection.season) {
        subject=row.argument;
      } else {
        final clip=TrackId.parse(room);
        if (clip==null) return;
        subject=(await api.film(clip.$1)).aid;
      }
      if (!valid()) return;
      final ok=await _confirmFilm(context,api,at.generation,action,subject,name,label:verb,
        target:action==FilmAction.unsave?at.query:'',
        detail:action==FilmAction.unsave?'仅移出「'+at.title+'」，其他收藏夹和原视频将保留。':null);
      if (!valid() || !ok) return;
      final affected=switch(action) {
        FilmAction.later || FilmAction.removeLater=>{MediaSection.later},
        FilmAction.follow || FilmAction.unfollow=>{MediaSection.following},
        FilmAction.subscribe || FilmAction.unsubscribe=>{MediaSection.animeList,MediaSection.dramaList},
        FilmAction.unsave=>{MediaSection.folder,MediaSection.folders},
        _=>{at.view},
      };
      feed.edited(at,affected,remove:verb==_removal(at,row)?room.id:null);
    } catch (error) {
      if (valid()) notice(context,_filmFailure(error));
    } finally {
      _managing=false;
    }
  }

  Future<void> _options(Room room) async {
    if (_home) { await _wordOptions(room);return; }
    final page=folder;
    final row=page[room.id];
    if (row==null) return;
    if (page.generation!=feed.api.viewerGeneration) { _choose(tabs.first);return; }
    room=row.room;
    page.last=room.id;
    final remove=_removal(page,row);
    final clip=row.target==MediaSection.partsMusic?null:TrackId.parse(room);
    final artist=row.target==MediaSection.author?row.argument:row.artistId;
    final liked=music && book.likes(room);
    final artistSaved=music && book.artists.containsKey(artist);
    final list=page.view==MediaSection.playlist;
    final queue=page.view==MediaSection.queue;
    final owner=deck;
    final validList=music && (list || row.target==MediaSection.playlist)?
        book.playlistGuard(list?page.query:row.argument):null;
    final all=page.entries.toList();
    final index=all.indexOf(row);
    final resume=row.playable && !room.id.value.contains('~s')?_resumeFor(row):null;
    final actions=[
      if (row.target!=null || !music && _needsPartChoice(row)) '打开' else if (resume!=null) ...['继续播放','从头播放'] else '播放',
      if (!music && clip!=null) ...[
        '视频详情',if (page.view!=MediaSection.later) '加入稍后再看',
      ],
      if (!music && remove==null && row.target==MediaSection.author) '关注创作者',
      if (!music && remove==null && row.target==MediaSection.season) '追番或追剧',
      if (row.target==MediaSection.playlist) ...['置顶','重命名','删除歌单'],
      if (music && row.target==MediaSection.partsMusic) '取消收藏专辑',
      if (music && page.view==MediaSection.recent) '移出最近播放',
      if (music && row.target==MediaSection.folder) ...['同步收藏夹','导入本机歌单'],
      if (music && row.target==MediaSection.savedFolder) ...[
        '设为推荐来源','更新本机副本','导入本机歌单','移除本机副本',
      ],
      if (music && page.view==MediaSection.daily && feed.copies?.byFolder==true && clip!=null) '换一首',
      if (music && clip!=null) ...[
        liked?'取消喜欢':'喜欢','添加到歌单','下一首播放','加入队列',
        if (queue || list) ...[if (index>0) '上移',if (index+1<all.length) '下移',list?'移出歌单':'移出队列'],
      ],
      if (clip!=null) ...[
        if (page.view!=MediaSection.partsMusic) music?'查看专辑':'选择分集','相关推荐',
      ],
      if (artist.isNotEmpty && row.target!=MediaSection.author) '作者投稿',
      if (artist.isNotEmpty) '作者合集',
      if (music && artist.isNotEmpty) artistSaved?'取消关注歌手':'关注歌手',
      if (room.shareId.sharePage!=null) '打开官方页面',
      if (remove!=null) remove,
    ];
    final picked=await _shelfOptions(context,room,
        [for (final label in actions) ClientWords.of(context,label)]);
    if (picked==null || !mounted || page!=folder || page.generation!=feed.api.viewerGeneration) return;
    if (owner!=deck) return;
    void edit(bool Function() commit,{String failure='音乐资料已更新，请重新选择'}) {
      if (!mounted || owner!=deck || page!=folder || page.generation!=feed.api.viewerGeneration) return;
      try {
        if (validList?.call()==false) {
          notice(context,ClientWords.of(context,'音乐资料已更新，请重新选择'));
        } else if (!commit()) {
          notice(context,ClientWords.of(context,failure));
        }
      } catch (_) {
        notice(context,ClientWords.of(context,'保存失败'));
      }
    }
    final action=actions[picked];
    switch(action) {
      case '打开' || '播放' || '继续播放': _openRoom(room);return;
      case '从头播放': await _showVideo(_restartVideo(row,resume));return;
      case '视频详情': await _details(room);return;
      case '从本机历史移除' || '从云历史移除' || '移出此收藏夹' ||
           '加入稍后再看' || '移出稍后再看' || '关注创作者' || '取消关注创作者' ||
           '追番或追剧' || '取消追番' || '取消追剧':
        await _manageVideo(page,row,action);return;
      case '选择分集' || '查看专辑':
        _push(music?MediaSection.partsMusic:MediaSection.parts,clip!.$1,room.title,
            history:music?null:row.cloud??page.history);return;
      case '相关推荐': _push(MediaSection.related,clip!.$1,'相关推荐');return;
      case '作者合集': _push(MediaSection.creatorLists,artist,
          row.target==MediaSection.author?room.title:room.name);return;
      case '作者投稿': _push(MediaSection.author,artist,room.name);return;
      case '打开官方页面':
        final id=room.shareId;
        final address=id.sharePage;
        if (address==null) return;
        try {
          if (await widget.s.visitRoom?.call(id)==true) return;
        } catch (_) { /* Offer a QR code when no browser is installed. */ }
        if (mounted && ModalRoute.isCurrentOf(context)!=false) {
          await _publicAddressFallback(context,widget.s,address);
        }
        return;
      case '取消收藏专辑':
        if (book.savedAlbum(row.argument)) this._favoriteAlbum(room);
        return;
      case '移出最近播放':
        try {
          book.removeRecent(room);
          _musicChanged();
        } catch (_) { notice(context,ClientWords.of(context,'保存失败')); }
        return;
      case '同步收藏夹' || '更新本机副本': await this._syncCopies(row.argument);return;
      case '移除本机副本': await this._removeCopy(row);return;
      case '设为推荐来源': await this._sourceChoice(select:row.argument);return;
      case '换一首': await this._changeDaily(room);return;
      case '导入本机歌单': await _importMusicFolder(row);return;
      case '添加到歌单': await _addToPlaylist(room);return;
      case '喜欢' || '取消喜欢':
        if (book.likes(room)!=liked) {
          notice(context,ClientWords.of(context,'音乐资料已更新，请重新选择'));
        } else {
          edit(()=>book.like(room),failure:'喜欢列表或音乐资料库已满');
        }
      case '下一首播放' || '加入队列':
        try {
          final ok=deck!.addToQueue(room,next:action=='下一首播放');
          notice(context,ok?'已更新队列':'曲目已在队列中或队列已满');
        } catch (_) {
          notice(context,ClientWords.of(context,'保存播放队列失败'));
        }
      case '移出队列':
        try {
          await deck!.removeFromQueue(room);
        } catch (_) {
          if (mounted) notice(context,ClientWords.of(context,'保存播放队列失败'));
        }
      case '上移' || '下移':
        final down=action=='下移';
        final neighbor=all[index+(down?1:-1)].room.id;
        edit(()=>book.moveAdjacent(room.id,neighbor,down:down,playlist:list?page.query:null));
      case '移出歌单': edit(()=>book.forget(page.query,room));
      case '关注歌手' || '取消关注歌手':
        try {
          if (book.artists.containsKey(artist)!=artistSaved ||
              !book.followArtist(artist,row.target==MediaSection.author?room.title:room.name)) {
            notice(context,ClientWords.of(context,'关注列表未更新'));
          }
        } catch (_) {
          notice(context,ClientWords.of(context,'关注列表未更新'));
        }
        feed.artistsChanged();
      case '置顶': edit(()=>book.pin(row.argument));
      case '重命名':
        final label=await _TvEditor.of(widget.s).askFor(context,widget.s,'重命名歌单','新的歌单名称',initial:row.argument,limit:64);
        if (!mounted || page!=folder || label==null) return;
        edit(()=>book.rename(row.argument,label),failure:'名称无效或已存在');
      case '删除歌单':
        final result=await _systemChoice(context,true,'删除歌单“'+room.title+'”？',['取消','仅删除本机歌单']);
        if (!mounted || page!=folder || result!=1) return;
        edit(()=>book.delete(row.argument));
    }
    if (mounted && music) _musicChanged();
  }

  Future<void> _clearVideoPositions() async {
    final history=store;
    if (history is! VideoProgressHistory) return;
    final page=folder;
    final marks=history as VideoProgressHistory;
    try {
      final version=marks.videoPositionVersion();
      if (version.isEmpty) {
        notice(context,'暂无本机视频进度');
        return;
      }
      final answer=await _systemChoice(context,true,'清除本机视频续播进度？',['取消','清除进度'],
        info:'移除哔哩哔哩视频、分集和剧集的本机位置。观看历史、歌单和云端记录会保留。');
      if (answer!=1 || !mounted || page!=folder) return;
      if (!marks.clearVideoPositions(version)) {
        notice(context,'本机视频进度已变化，请重新确认');
        return;
      }
      setState(_forgetVideoMarks);
      notice(context,'已清除视频续播进度');
    } catch (_) {
      if (mounted) notice(context,'本机进度暂不可用，请重试');
    }
  }

  Future<void> _clearRecent() async {
    final current=folder,owner=deck;
    if (owner==null) return;
    final expected=book.recent.map((e)=>e.id).toList(growable:false);
    final choice=await _systemChoice(context,true,'清空本机的最近播放记录？',
        ['取消','清空最近播放'],info:'保留已保存的歌单、喜欢和当前队列。');
    if (choice==1 && mounted && current==folder && music && owner==deck) {
      try {
        if (!book.clearRecent(expected)) notice(context,ClientWords.of(context,'音乐资料已更新，请重新选择'));
      } catch (_) {
        notice(context,ClientWords.of(context,'保存失败'));
      }
      _musicChanged();
    }
  }

  Future<void> _cloudSettings() async {
    final at=folder,source=feed.api,isMusic=music;
    bool active()=>mounted && folder==at && source.viewerGeneration==at.generation &&
        ModalRoute.of(context)?.isCurrent==true;
    if (!active() || _managing) return;
    _managing=true;
    try {
      final option=await CloudHistoryChoice.open(source,store,music:isMusic);
      if (!active() || !option.current) return;
      final label=ClientWords.of(context,isMusic?'音乐记录同步':'视频进度同步');
      final detail=ClientWords.of(context,isMusic?
          '开启后，从下一首开始，将歌曲编号与分集编号记入哔哩哔哩云历史。':
          '开启后，从下次播放开始，将视频编号、分集编号和播放位置同步到哔哩哔哩。');
      final description=option.enabled?
          ClientWords.of(context,'关闭后停止回传，已同步的记录会保留。'):detail;
      final next=option.enabled?'关闭同步':'开启同步';
      final pick=await _systemChoice(context,true,label,[
        ClientWords.of(context,'取消'),ClientWords.of(context,next),
      ],info:'UID '+option.owner+'\n\n'+description);
      if (!active() || pick!=1) return;
      option.setEnabled(!option.enabled);
      notice(context,label+' · '+ClientWords.of(context,option.enabled?'已关闭':'已开启'));
    } catch (error) {
      if (!active()) return;
      if (error is Failure && error.kind==Problem.login) {
        final login=await _systemChoice(context,true,ClientWords.of(context,'请先登录哔哩哔哩账号'),
            [ClientWords.of(context,'取消'),ClientWords.of(context,'平台账号')]);
        if (active() && login==1) await _accounts();
      } else {
        notice(context,ClientWords.of(context,error is Failure?error.description:'同步设置保存失败'));
      }
    } finally {
      _managing=false;
      if (active()) widget.focus.requestFocus();
    }
  }

  Future<void> _accounts() async {
    await widget.s.manageAccounts(context);
    if (mounted) _choose(tabs.first);
  }

  Future<void> _settings() async {
    final player=deck;
    if (player==null) return;
    await _musicSettings(context,player);
    if (mounted) _musicChanged();
  }

  bool remote(String action) {
    if (_typing) {
      if (action=='ok') {
        if (!input.hasFocus) {
          input.requestFocus();
          return true;
        }
        _submit();
        return true;
      }
      if (action=='back') return back();
      return false;
    }
    if (action=='back') {
      if (!back()) widget.onMenu();
      return true;
    }
    if (action=='refresh') {feed.refresh();return true;}
    final player=deck;
    if (player!=null) {
      if (action=='play' || action=='pause') {
        if (player.playing!=(action=='play')) player.toggle();
        return true;
      }
      if (action=='next' || action=='previous') {
        player.step(previous:action=='previous');
        return true;
      }
    }
    if (!widget.focus.hasFocus) return false;
    return shelf.currentState?.remote(action)??false;
  }

  @override
  Widget build(BuildContext context) {
    final current=folder,player=deck;
    final selected=player?.book.current?.id;
    final stale=current.generation!=feed.api.viewerGeneration;
    final home=_home;
    final recent=search && !feed.nested?_recent:const <String>[];
    final updates=current.view==MediaSection.artistUpdates;
    final songs=music && !home && !const {MediaSection.creatorLists,MediaSection.playlists,MediaSection.folders,MediaSection.savedFolders,MediaSection.users,
        MediaSection.artists,MediaSection.albums,MediaSection.following}.contains(current.view);
    final items=home?_wordRows(recent,stale?const []:current.words):<_ShelfRoom>[
      if (!stale) for(final row in current.entries)
        if (row.cloud!=null) _historyCard(row)
        else if (row.target==MediaSection.savedFolder && feed.copies?.folder(row.argument)!=null)
          this._copyCard(row,feed.copies!.folder(row.argument)!)
        else if (row.target==MediaSection.creatorList)
          (room:Room(row.room.id,title:row.room.title,name:ClientWords.of(context,row.room.name),
              cover:row.room.cover),caption:'',marked:false)
        else (room:row.room,caption:row.caption,marked:songs && player?.playing==true &&
          TrackId.convert(row.room,audio:true)?.id==selected)
    ];
    final marks=<RoomId,VideoBookmark>{
      if (!music && !stale) for(final row in current.entries)
        if (_progressFor(row) case final value?) row.room.id:value,
    };
    final series=current.view==MediaSection.season?'ss'+current.query:
        current.view==MediaSection.parts?current.query:null;
    final savedMark=series==null || music || stale?null:
        current.history==null?_marks[series]:current.history!.bookmark;
    final opening=stale?null:current.history?.opening;
    final episodeFocus=opening==null?null:current.entries
        .where((row)=>current.matchesProgress(row,opening)).firstOrNull?.room.id;
    final match=savedMark==null?null:items.indexed.where((pair)=>
        marks[pair.$2.room.id]?.cid==savedMark.cid).firstOrNull;
    final resume=match==null || savedMark==null || !savedMark.resumable?null:
        savedMark.atPage(TrackId.parse(match.$2.room)?.$2??match.$1+1);
    final profile=stale?null:current.profile;
    final marker=search && !feed.nested;
    final filters=<_ShelfAction>[
      if (feed.nested) ...[
        _action('返回上一级',back),
        _action(ClientWords.of(context,current.view.label),feed.refresh,active:true),
      ] else for (final choice in tabs)
        _action(ClientWords.of(context,choice.$3),()=>_choose(choice),active:marker?_scope==choice.$1:
            current.view==choice.$1 && current.query==choice.$2),
    ];
    final album=music && current.view==MediaSection.partsMusic && !stale?current.album:null;
    final favorite=album!=null && book.savedAlbum(current.query);
    final daily=current.view==MediaSection.daily;
    final saved=current.view==MediaSection.savedFolders;
    final cloud=current.view==MediaSection.folders;
    final generating=daily && feed.busy && feed.progress!=null;
    final copies=feed.copies;
    final sourceTitle=copies==null?'':copies.byFolder?copies.title:ClientWords.of(context,copies.title);
    final actions=<_ShelfAction>[
      if (generating) _action(ClientWords.of(context,'取消'),feed.cancelLoading),
      if (feed.nested) _action('返回',back),
      if (resume!=null && match!=null)
        _action(ClientWords.of(context,'继续播放 · 第 {page} 集 · {time}',args:{
          'page':resume.page.toString(),'time':_duration(Duration(milliseconds:resume.positionMs)),
        }),(){
          if (folder!=current || current.generation!=feed.api.viewerGeneration) return;
          current.last=match.$2.room.id;
          unawaited(_showVideo(resume.resume(match.$2.room)));
        }),
      ...this._profileActions(current),
      if (!home && items.isNotEmpty) _action('已加载 '+items.length.toString()+' 项',()=>
        _roomBreakdown(context,widget.s,'当前列表统计',items.map((r)=>r.room),unit:'项',hint:current.title),id:'shelf.count'),
      if (!music && current.view==MediaSection.local && store is VideoProgressHistory)
        _action(ClientWords.of(context,'清除续播进度'),_clearVideoPositions),
      if (!stale && current.view==MediaSection.author) ...[
        _action('排序 · '+current.sort.title,_sortAuthor),
        _action(ClientWords.of(context,'作者合集'),
            ()=>_push(MediaSection.creatorLists,current.query,current.title)),
      ],
      if (marker) ...[
        _action(ClientWords.of(context,'输入关键词'),_keyboard),
        _action(ClientWords.of(context,'手机输入'),_phoneSearch),
        if (!home) _action(ClientWords.of(context,'热搜'),_showWords),
        if (recent.isNotEmpty) ...[
          if (!home) _action(ClientWords.of(context,'最近搜索'),() async {
            final i=await _systemChoice(context,true,ClientWords.of(context,'最近搜索'),recent);
            if (mounted && folder==current && i!=null) _submit(recent[i]);
          }),
          _action(ClientWords.of(context,'清空历史'),_clearQueries),
        ],
      ],
      if (player!=null) ...[
        if (player.book.current!=null) _action('打开播放器',_player),
        if (album!=null && !feed.busy) ...[
          _action(ClientWords.of(context,favorite?'取消收藏专辑':'收藏专辑'),
              ()=>this._favoriteAlbum(album),active:favorite),
          _action(ClientWords.of(context,'整张专辑加入歌单'),this._albumToList),
          if (album.userId.isNotEmpty) _action(ClientWords.of(context,'作者主页'),
              ()=>_push(MediaSection.author,album.userId,album.name)),
        ],
        if (daily && !feed.busy) ...[
          _action(ClientWords.of(context,'选择推荐来源'),()=>this._sourceChoice()),
          if (copies?.byFolder==true)
            _action(ClientWords.of(context,'换一批'),()=>this._changeDaily()),
        ],
        if ((cloud || saved) && !feed.busy && !stale && (saved || items.isNotEmpty))
          _action(ClientWords.of(context,'同步全部收藏夹'),()=>this._syncCopies()),
        if (saved && !feed.busy) _action(ClientWords.of(context,'云收藏夹'),
            ()=>_push(MediaSection.folders,'','云收藏夹')),
        if (current.view==MediaSection.savedFolder && !feed.busy && !stale) ...[
          _action(ClientWords.of(context,'设为推荐来源'),()=>this._sourceChoice(select:current.query)),
          _action(ClientWords.of(context,'更新本机副本'),()=>this._syncCopies(current.query)),
        ],
        if (widget.pane==_TvPane.musicPlaylists && !feed.nested && current.view==MediaSection.playlists) ...[
          _action(ClientWords.of(context,'新建歌单'),()=>_create()),
          _action(ClientWords.of(context,'导入外部歌单'),()=>_keyboard(importing:true)),
        ],
        if (songs && items.isNotEmpty) _action(ClientWords.of(context,
            items.length>1000?'播放前 1000 首':'播放全部'),()=>_openRoom(items.first.room)),
        if (current.view==MediaSection.recent && items.isNotEmpty) _action('清空最近播放',_clearRecent),
        _action(ClientWords.of(context,'音乐设置'),_settings),
      ],
      if (!stale && current.view==MediaSection.onlineHistory)
        _action(ClientWords.of(context,music?'音乐记录同步':'视频进度同步'),_cloudSettings),
      if (current.problem?.kind==Problem.login || !music && (current.view==MediaSection.author ||
          current.view==MediaSection.season) || widget.pane==_TvPane.videoMine ||
          widget.pane==_TvPane.musicMine) _action('平台账号',_accounts),
      if (updates && !stale && current.missedArtists>0 && current.problem==null)
        _action(ClientWords.of(context,'仅重试失败项'),()=>unawaited(feed.load(retryArtists:true))),
      if (!generating) _action(ClientWords.of(context,current.problem==null?'刷新':'重试'),
          current.problem!=null && current.next!=null?()=>unawaited(feed.load(more:true)):feed.refresh,id:'shelf.refresh'),
      if (current.next!=null && current.problem==null)
        _action(feed.busy?'加载中':ClientWords.of(context,updates?'下一组歌手':'下一批'),_more,id:'shelf.next'),
    ];
    final empty=stale?'账号已切换，请刷新':generating?
        ClientWords.of(context,'查找相似音乐 · {i}/{total}',args:{'i':feed.progress!.$1,'total':feed.progress!.$2}):
        feed.busy?'正在读取…':current.problem?.description??
        (saved?'暂无本机副本，请从云收藏夹同步':
        current.view==MediaSection.onlineHistory && current.next!=null?'本页没有可播放记录，请选择下一批':
        home?'选择搜索范围，输入关键词或由已配对手机输入':
        updates && book.artists.isEmpty?'关注歌手后，这里会显示最新投稿':
        current.view==MediaSection.queue?'在音乐搜索或歌单中选择歌曲开始播放':'暂无内容');
    final accent=Theme.of(context).colorScheme;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if (_typing)
        Padding(padding:const EdgeInsets.only(bottom:8),child:Row(children:[
          Expanded(child:TextField(controller:query,focusNode:input,
            style:const TextStyle(color:_tvInk),
            maxLength:_inputLimit,textInputAction:TextInputAction.search,onSubmitted:_submit,
            decoration:InputDecoration(labelText:ClientWords.of(context,_importing?'歌单链接、编号或已配对手机输入':'输入关键词或使用已配对手机输入'),
              counterText:'',border:const OutlineInputBorder(),isDense:true))),
          if (_importing) IconButton(tooltip:ClientWords.of(context,'粘贴分享内容'),onPressed:() async {
            final revision=_editId,before=query.value;
            String? value;
            try {
              value=(await Clipboard.getData(Clipboard.kTextPlain))?.text;
            } catch (_) {
              if (mounted && _importing && revision==_editId) notice(context,'读取剪贴板失败');
              return;
            }
            if (!mounted || revision!=_editId || !_typing || !_importing ||
                query.value!=before || value==null || ModalRoute.of(context)?.isCurrent!=true) return;
            if (value.length>_inputLimit) { notice(context,'分享文字过长，请仅粘贴链接');return; }
            query.text=value.replaceAll(RegExp(r'[\r\n]+'),' ');
            input.requestFocus();
          },icon:const Icon(Icons.content_paste)),
          IconButton(tooltip:ClientWords.of(context,_importing?'识别歌单':'搜索'),onPressed:()=>_submit(),icon:const Icon(AstraIcons.search)),
          IconButton(tooltip:'取消',onPressed:back,icon:const Icon(Icons.close)),
        ])),
      if (feed.busy) const LinearProgressIndicator(minHeight:2),
      if (!feed.busy && current.problem!=null && items.isNotEmpty)
        Text(ClientWords.of(context,current.problem!.description),
            maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(color:accent.error)),
      if (updates && !stale && current.missedArtists>0 && current.problem==null)
        Text(ClientWords.of(context,'有 {count} 位歌手的投稿未加载',
            args:{'count':current.missedArtists.toString()}),
            maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:_tvSoft)),
      Expanded(child:_TvShelf(key:shelf,s:widget.s,focus:widget.focus,
        compactEpisodes:current.view==MediaSection.season,
        profile:profile,profileLine:profile==null?'':this._profileLine(profile),
        title:(stale?ClientWords.of(context,'账号已切换，请刷新'):album?.title??this._profileTitle(current))+
          (marker && !home && current.query.isNotEmpty?' · '+current.query:'')+
          (daily && sourceTitle.isNotEmpty?' · '+sourceTitle:''),
        actions:actions,filters:filters,items:items,tracks:songs,progress:marks,
        onMenu:widget.onMenu,empty:ClientWords.of(context,empty),revision:current,restore:current.last??match?.$2.room.id??episodeFocus,
        more:updates || current.next==null || feed.busy || current.problem!=null?null:_more,
        onOpen:_openRoom,onOptions:_options)),
      if (player!=null && selected!=null && MediaQuery.sizeOf(context).height>420)
        _MusicStrip(player,_player),
    ]);
  }
}
