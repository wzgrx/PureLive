part of '../astra_presentation.dart';

typedef _TabChoice=(MediaSection,String,String);

class _TvMedia extends StatefulWidget {
  const _TvMedia(this.s,this.pane,this.open,this.onMenu,this.focus,{super.key,this.deck});
  final Services s;
  final _TvPane pane;
  final _RoomOpen open;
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
  bool _typing=false,_importing=false;
  int get _inputLimit=>_importing?512:128;
  String get _recentKey=>music?'tv.music.queries':'tv.video.queries';
  List<String> get _recent {
    final raw=store.preference(_recentKey);
    return raw is List?raw.whereType<String>().where((e)=>e.isNotEmpty && e.length<=128 &&
        !e.contains('://') && widget.s.extractLinks(e).isEmpty).take(15).toList():[];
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
      (MediaSection.playlists,'','自建歌单'),(MediaSection.likes,'','喜欢的音乐'),(MediaSection.folders,'','云收藏夹')],
    _TvPane.musicDiscover=>const [
      (MediaSection.daily,'','每日推荐'),(MediaSection.dynamics,'','动态'),(MediaSection.charts,'3','音乐排行')],
    _TvPane.musicMine=>const [
      (MediaSection.likes,'','喜欢'),(MediaSection.artists,'','关注歌手'),(MediaSection.recent,'','最近播放'),
      (MediaSection.following,'','账号关注'),(MediaSection.folders,'','云收藏夹')],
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
    if (widget.pane!=old.pane || widget.deck!=old.deck) {
      old.deck?.removeListener(_musicChanged);
      feed.dispose();
      _reset();
    }
  }
  void _reset() {
    _generation++;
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
      if (widget.pane==_TvPane.videoAreas && folder.categories.length>1) {
        _categories=folder.categories;
      }
      setState((){});
    },music:deck?.book);
    _choose(tabs.first);
  }

  void _musicChanged() {
    if (!mounted) return;
    if (const {MediaSection.queue,MediaSection.recent,MediaSection.likes,MediaSection.playlists,
        MediaSection.playlist,MediaSection.artists}.contains(folder.view)) {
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

  void _choose(_TabChoice option) {
    final term=search?query.text.trim():option.$2;
    unawaited(feed.show(option.$1,query:term,title:widget.pane.title));
  }

  void _push(MediaSection type,String arg,String title) {
    unawaited(feed.show(type,query:arg,title:title,push:true));
  }

  bool back() {
    if (_typing) {
      if (_importing) query.clear();
      _importing=false;
      setState(()=>_typing=false);
      widget.focus.requestFocus();
      return true;
    }
    if (feed.back()) return true;
    if (search && query.text.isNotEmpty) {
      query.clear();
      _choose(tabs.first);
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
    final n=await _systemChoice(context,true,music?'清空音乐搜索历史？':'清空视频搜索历史？',
        ['保留','清空'],info:'只清空当前分类，不影响直播搜索与播放记录。');
    if(mounted && generation==_generation && n==1) {
      store.setPreference(_recentKey,<String>[]);
      setState((){});
    }
  }

  void _keyboard({bool importing=false}) async {
    if(!importing && widget.s.operatingSystem=='android') {
      final generation=_generation;
      final word=await _TvEditor.of(widget.s).askFor(context,widget.s,
          music?'搜索音乐':'搜索视频','请输入关键词',initial:query.text,limit:128,share:true);
      if(!mounted || generation!=_generation || !search) return;
      widget.focus.requestFocus();
      if(word!=null && word.isNotEmpty) _submit(word);
      return;
    }
    _importing=importing;
    if (importing) query.clear();
    setState(()=>_typing=true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _typing) input.requestFocus();
    });
  }

  bool receive(int id,String value) {
    if (!(search || _importing) || !_typing || !input.hasFocus || identityHashCode(input)!=id ||
        value.length>_inputLimit || value.contains(RegExp(r'[\r\n]'))) return false;
    query.value=TextEditingValue(text:value,selection:TextSelection.collapsed(offset:value.length));
    return true;
  }

  void _submit([String? selected]) {
    final word=(selected??query.text).trim();
    if (_importing && word.isNotEmpty && word.length<=_inputLimit && music) {
      back();
      unawaited(_externalList(context,deck!,word));
      return;
    }
    if (!search || word.isEmpty || word.length>128) return;
    if(word.contains('://') || widget.s.extractLinks(word).isNotEmpty) {
      notice(context,'直播间链接请使用直播搜索，歌单链接请在歌单中导入');
      return;
    }
    query.text=word;
    store.setPreference(_recentKey,{word,..._recent}.take(15).toList());
    final page=tabs.where((entry)=>entry.$1==folder.view).firstOrNull??tabs.first;
    setState(()=>_typing=false);
    widget.focus.requestFocus();
    _choose(page);
  }

  void _more() {
    if (!feed.busy && folder.next!=null && folder.problem==null) unawaited(feed.load(more:true));
  }

  void _openRoom(Room room) {
    if (folder.generation!=feed.api.viewerGeneration) { _choose(tabs.first);return; }
    final row=folder[room.id];
    if (row==null) return;
    folder.last=room.id;
    if (row.target case final page?) {
      _push(page,row.argument,room.title);
      return;
    }
    if (music) {
      if (TrackId.parse(room)==null) { notice(context,'此条目没有可播放的音乐分集');return; }
      try {
        if (folder.view==MediaSection.queue) {
          book.jump(room);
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
      unawaited(_showVideo(room));
    }
  }

  Future<void> _showVideo(Room room) async {
    final item=folder;
    await widget.open(room,origin:item.entries.where((e)=>e.playable).map((e)=>e.room));
    if (!mounted || item!=folder) return;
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
    if (!book.create(title)) { notice(context,'检查名称是否为空、过长或重复');return; }
    if (item!=null) book.add(title.trim(),[item]);
    _musicChanged();
  }

  Future<void> _addToPlaylist(Room item) async {
    final lists=book.lists.toList(),generation=_generation;
    final choice=await _systemChoice(context,true,'添加到歌单',['新建歌单',...lists]);
    if (!mounted || choice==null || generation!=_generation) return;
    if (choice==0) {
      await _create(item:item);
    } else {
      final count=book.add(lists[choice-1],[item]);
      notice(context,count==0?'已在歌单中或已达到容量上限':'已添加到 '+lists[choice-1]);
    }
  }

  Future<void> _syncFolder(ShelfEntry entry) async {
    final title=entry.room.title.trim().characters.take(64).toString();
    final destination=await _TvEditor.of(widget.s).askFor(context,widget.s,'将收藏夹导入本机歌单','歌单名称',initial:title,limit:64);
    if (!mounted || destination==null || destination.trim().isEmpty) return;
    final key=destination.trim(),ticket=_generation,source=feed.api;
    final viewer=source.viewerGeneration;
    final tracks=<Room>[];
    final visited=<String?>{};
    String? cursor;
    try {
      do {
        if (!visited.add(cursor)) break;
        final data=await source.shelf(MediaSection.folder,argument:entry.argument,cursor:cursor);
        if (!mounted || _generation!=ticket || source.viewerGeneration!=viewer) return;
        tracks.addAll(data.items.where((row)=>row.playable).map((row)=>row.room));
        cursor=data.next;
      } while (cursor!=null && tracks.length<1000 && visited.length<50);
      if (tracks.isEmpty) {notice(context,'没有可导入的曲目');return;}
      if (!book.lists.contains(key) && !book.create(key)) {notice(context,'歌单名称无效或数量已达上限');return;}
      final count=book.add(key,tracks);
      notice(context,'已新增 '+count.toString()+' 首'+(cursor==null?'':'，已达到本次导入上限'));
      _musicChanged();
    } catch (e) {
      if (mounted) notice(context,e is Failure?e.description:'导入失败，请稍后重试');
    }
  }

  Future<void> _options(Room room) async {
    final page=folder;
    final row=page[room.id];
    if (row==null) return;
    page.last=room.id;
    final clip=TrackId.parse(room);
    final artist=row.target==MediaSection.author?row.argument:row.artistId;
    final liked=music && book.likes(room);
    final artistSaved=music && book.artists.containsKey(artist);
    final list=page.view==MediaSection.playlist;
    final queue=page.view==MediaSection.queue;
    final all=page.entries.toList();
    final index=all.indexOf(row);
    final actions=[
      if (row.target!=null) '打开' else '播放',
      if (row.target==MediaSection.playlist) ...['置顶','重命名','删除歌单'],
      if (music && row.target==MediaSection.folder) '导入本机歌单',
      if (music && clip!=null) ...[
        liked?'取消喜欢':'喜欢','添加到歌单','下一首播放','加入队列',
        if (queue || list) ...[if (index>0) '上移',if (index+1<all.length) '下移',list?'移出歌单':'移出队列'],
      ],
      if (clip!=null) ...['选择分集','相关推荐'],
      if (artist.isNotEmpty && row.target!=MediaSection.author) '作者投稿',
      if (music && artist.isNotEmpty) artistSaved?'取消关注歌手':'关注歌手',
      if (room.id.publicPage!=null) '打开官方页面',
    ];
    final picked=await _shelfOptions(context,room,actions);
    if (picked==null || !mounted || page!=folder || page.generation!=feed.api.viewerGeneration) return;
    final action=actions[picked];
    switch(action) {
      case '打开' || '播放': _openRoom(room);return;
      case '选择分集': _push(music?MediaSection.partsMusic:MediaSection.parts,clip!.$1,room.title);return;
      case '相关推荐': _push(MediaSection.related,clip!.$1,'相关推荐');return;
      case '作者投稿': _push(MediaSection.author,artist,room.name);return;
      case '打开官方页面': await widget.s.releases.browse(room.id.publicPage!);return;
      case '导入本机歌单': await _syncFolder(row);return;
      case '添加到歌单': await _addToPlaylist(room);return;
      case '喜欢' || '取消喜欢':
        if (!book.like(room)) notice(context,'喜欢列表或音乐资料库已满');
      case '下一首播放' || '加入队列':
        final ok=book.enqueue(room,next:action=='下一首播放');
        notice(context,ok?'已更新队列':'曲目已在队列中或队列已满');
      case '移出队列':
        if (book.remove(room)) {
          if (book.current==null) { await deck!.stop(); }
          else if (deck!.playing) { unawaited(deck!.play()); }
          else { await deck!.stop(); }
        }
      case '上移' || '下移':
        book.move(index,index+(action=='下移'?1:-1),playlist:list?page.query:null);
      case '移出歌单': book.forget(page.query,room);
      case '关注歌手' || '取消关注歌手':
        book.followArtist(artist,row.target==MediaSection.author?room.title:room.name);
      case '置顶': book.pin(row.argument);
      case '重命名':
        final label=await _TvEditor.of(widget.s).askFor(context,widget.s,'重命名歌单','新的歌单名称',initial:row.argument,limit:64);
        if (!mounted || page!=folder || label==null) return;
        if (!book.rename(row.argument,label)) notice(context,'名称无效或已存在');
      case '删除歌单':
        final result=await _systemChoice(context,true,'删除歌单“'+room.title+'”？',['取消','仅删除本机歌单']);
        if (!mounted || page!=folder || result!=1) return;
        book.delete(row.argument);
    }
    if (mounted && music) _musicChanged();
  }

  Future<void> _clearRecent() async {
    final current=folder;
    final choice=await _systemChoice(context,true,'清空本机的最近播放记录？',
        ['取消','清空最近播放'],info:'保留已保存的歌单、喜欢和当前队列。');
    if (choice==1 && mounted && current==folder && music) {
      book.clearRecent();
      _musicChanged();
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
    final songs=music && !const {MediaSection.playlists,MediaSection.folders,MediaSection.users,
        MediaSection.artists,MediaSection.following}.contains(current.view);
    final items=<_ShelfRoom>[
      for(final row in current.entries)
        (room:row.room,caption:row.caption,marked:songs && player?.playing==true &&
          TrackId.convert(row.room,audio:true)?.id==selected)
    ];
    final marker=search && !feed.nested;
    final filters=<_ShelfAction>[
      if (feed.nested) ...[
        _action('返回上一级',back),
        _action(current.view.label,feed.refresh,active:true),
      ] else for (final choice in tabs)
        _action(choice.$3,()=>_choose(choice),active:current.view==choice.$1 &&
          (marker || current.query==choice.$2)),
    ];
    final actions=<_ShelfAction>[
      if (feed.nested) _action('返回',back),
      if (marker) ...[
        _action('输入关键词',_keyboard),_action('手机输入',_phoneSearch),
        if (_recent.isNotEmpty) ...[
          _action('最近搜索',() async {
            final words=_recent;
            final i=await _systemChoice(context,true,'最近搜索',words);
            if (mounted && i!=null) _submit(words[i]);
          }),
          _action('清空历史',_clearQueries),
        ],
      ],
      if (player!=null) ...[
        if (player.book.current!=null) _action('打开播放器',_player),
        if (widget.pane==_TvPane.musicPlaylists && !feed.nested) ...[
          _action('新建歌单',()=>_create()),
          _action('导入外部歌单',()=>_keyboard(importing:true)),
        ],
        if (songs && items.isNotEmpty) _action('播放全部',()=>_openRoom(items.first.room)),
        if (current.view==MediaSection.recent && items.isNotEmpty) _action('清空最近播放',_clearRecent),
        _action('音乐设置',_settings),
      ],
      if (current.problem?.kind==Problem.login || widget.pane==_TvPane.videoMine ||
          widget.pane==_TvPane.musicMine) _action('平台账号',_accounts),
      _action(current.problem==null?'刷新':'重试',feed.refresh),
      if (current.next!=null) _action(feed.busy?'加载中':'下一批',_more),
    ];
    final empty=feed.busy?'正在读取…':current.problem?.description??
        (marker && current.query.isEmpty?'选择搜索范围，输入关键词或由已配对手机输入':
        current.view==MediaSection.queue?'在音乐搜索或歌单中选择歌曲开始播放':'暂无内容');
    final accent=Theme.of(context).colorScheme;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if (_typing)
        Padding(padding:const EdgeInsets.only(bottom:8),child:Row(children:[
          Expanded(child:TextField(controller:query,focusNode:input,
            style:const TextStyle(color:_tvInk),
            maxLength:_inputLimit,textInputAction:TextInputAction.search,onSubmitted:_submit,
            decoration:InputDecoration(labelText:_importing?'歌单链接、编号或已配对手机输入':'输入关键词或使用已配对手机输入',
              counterText:'',border:const OutlineInputBorder(),isDense:true))),
          if (_importing) IconButton(tooltip:'粘贴分享内容',onPressed:() async {
            final value=(await Clipboard.getData(Clipboard.kTextPlain))?.text;
            if (!mounted || !_typing || !_importing || value==null) return;
            if (value.length>_inputLimit) { notice(context,'分享文字过长，请仅粘贴链接');return; }
            query.text=value.replaceAll(RegExp(r'[\r\n]+'),' ');
            input.requestFocus();
          },icon:const Icon(Icons.content_paste)),
          IconButton(tooltip:_importing?'识别歌单':'搜索',onPressed:()=>_submit(),icon:const Icon(Icons.search)),
          IconButton(tooltip:'取消',onPressed:back,icon:const Icon(Icons.close)),
        ])),
      if (feed.busy) const LinearProgressIndicator(minHeight:2),
      if (!feed.busy && current.problem!=null && items.isNotEmpty)
        Text(current.problem!.description,maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(color:accent.error)),
      Expanded(child:_TvShelf(key:shelf,s:widget.s,focus:widget.focus,
        title:current.title+(marker && current.query.isNotEmpty?' · '+current.query:''),
        actions:actions,filters:filters,items:items,tracks:songs,
        onMenu:widget.onMenu,empty:empty,revision:current,restore:current.last,
        more:current.next==null || feed.busy || current.problem!=null?null:_more,
        onOpen:_openRoom,onOptions:_options)),
      if (player!=null && selected!=null && MediaQuery.sizeOf(context).height>420)
        _MusicStrip(player,_player),
    ]);
  }
}
