part of '../astra_presentation.dart';

/// Source identity and the platform's opaque category ID are both required.
/// The same title can appear under different providers or parent categories.
class _AreaLink {
  const _AreaLink(this.site, this.code, this.label);
  static _AreaLink? fromRoom(Services services, Room room) {
    final code = room.areaId;
    if (code.isEmpty || code == '0' || !RegExp(r'^[\w,.-]{1,96}$').hasMatch(code)) return null;
    final site = services.catalog.all.whereType<AreaSource>()
        .where((s) => s.id == room.id.source).firstOrNull;
    if (site == null) return null;
    return _AreaLink(site,code,room.group.isNotEmpty ? room.group : '分区 ' + code);
  }
  final AreaSource site;
  final String code, label;
  String get key => site.id + ':' + code;
  String get section => label.contains(' · ') ? label.split(' · ').first : '全部';
  String get title => label.contains(' · ') ? label.split(' · ').skip(1).join(' · ') : label;
  Json get data => {'source':site.id,'code':code,'name':label};
  LiveArea get tile => LiveArea(id:key,name:title,platform:site.title,mark: _short(title));

  String _short(String name) {
    const marks = {'英雄联盟':'LOL','无畏契约':'VAL','魔兽世界':'WOW','王者荣耀':'王者',
      '云顶之弈':'TFT','绝地求生':'PUBG','守望先锋':'OW','反恐精英':'CS','永劫无间':'永劫'};
    if (marks.containsKey(name)) return marks[name]!;
    if (name.startsWith('全部')) return 'ALL';
    return name.characters.take(5).toString();
  }
}

class _AreaShelf {
  _AreaShelf(this.services);
  final Services services;

  List<_AreaLink> read() {
    final sites = {for (final site in services.catalog.all.whereType<AreaSource>()) site.id:site};
    final saved = services.library.preference('savedAreas');
    if (saved is! List) return [];
    final result = <String,_AreaLink>{};
    for (final row in saved.whereType<Json>().take(2048)) {
      final site = sites[row['source']], code = row['code'], title = row['name'];
      if (site == null || code is! String || title is! String ||
          !RegExp(r'^[\w,.-]{1,96}$').hasMatch(code) || title.trim().isEmpty || title.length > 150) continue;
      final link = _AreaLink(site,code,title);
      result[link.key] = link;
    }
    return result.values.toList();
  }

  bool contains(_AreaLink item) => read().any((v) => item.key == v.key);
  void change(Iterable<_AreaLink> items, bool follow) {
    final all = services.library.preference('savedAreas');
    final current = <String,Json>{};
    if (all is List) {
      for (final row in all.whereType<Json>()) {
        final site = row['source'], id = row['code'];
        if (site is! String || id is! String) continue;
        final prefix = ['missevan','tiktok'].contains(site) ? (row['areaType'] ?? '').toString() + ':' : '';
        current['$site:$prefix$id'] = row;
      }
    }
    for (final item in items) {
      if (follow) {
        current[item.key] = item.data;
      } else {
        current.remove(item.key);
      }
    }
    if (current.length > 2048) throw const Failure(Problem.unavailable,'已达到关注分区上限');
    services.library.setPreference('savedAreas',current.values.toList());
  }
}

class _SiteBadge extends StatelessWidget {
  const _SiteBadge(this.source);
  final Source source;
  static const marks={
    '17live','acfun','baidulive','bigo','bilibili','cc','chzzk',
    'douyin','douyu','fc2live','huya','inke','iptv','jdlive',
    'kick','kilakila','kuaishou','kugoulive','liveme','looklive','missevan',
    'niconico','pandalive','picarto','showroom','sixroom','soop','steambroadcast',
    'tiktok','twitcasting','twitch','weibo','xiaohongshu','youtube','yy',
  };

  static AssetImage? image(String id) =>
      marks.contains(id) ? AssetImage('assets/platforms/'+id+'.webp') : null;

  @override
  Widget build(BuildContext context) {
    if (!marks.contains(source.id)) return _fallback();
    final pixels=(MediaQuery.devicePixelRatioOf(context)*20).round().clamp(20,120);
    return ExcludeSemantics(child:ClipRRect(borderRadius:BorderRadius.circular(5),
      child:Image.asset('assets/platforms/'+source.id+'.webp',width:20,height:20,
        cacheWidth:pixels,fit:BoxFit.contain,errorBuilder:(_,_,_)=>_fallback())));
  }

  Widget _fallback() {
    final (color,mark) = switch (source.id) {
      'bilibili'=>(0xffe74b86,'哔'), 'douyu'=>(0xffed561a,'鱼'),
      'huya'=>(0xffe78004,'虎'), 'douyin'||'tiktok'=>(0xff131419,'♪'),
      'kuaishou'=>(0xfff05219,'快'), 'xiaohongshu'=>(0xffe71838,'小红书'),
      'twitch'=>(0xff7840dd,'T'), 'looklive'=>(0xffcc2246,'L'),
      'youtube'=>(0xffd41721,'▶'), 'iptv'=>(0xff0a7394,'TV'),
      'soop'=>(0xff117bf5,'S'), 'cc'=>(0xffd43b29,'CC'),
      'yy'=>(0xffe7a707,'YY'), 'acfun'=>(0xffdf3549,'Ac'),
      'picarto'=>(0xff147666,'P'), 'twitcasting'=>(0xff087ebf,'TC'),
      'missevan'=>(0xffea365e,'M'), 'inke'=>(0xff167da0,'映'),
      'kilakila'=>(0xff826ecc,'K'), 'niconico'=>(0xff29292b,'N'),
      'weibo'=>(0xffcf251b,'微'), 'showroom'=>(0xff185872,'SR'),
      'chzzk'=>(0xff006857,'CH'), 'kick'=>(0xff186e15,'K'),
      'liveme'=>(0xff9036bb,'LM'), 'bigo'=>(0xff008b93,'B'),
      'pandalive'=>(0xff45476d,'P'), 'fc2live'=>(0xffb13729,'FC2'),
      'steambroadcast'=>(0xff164775,'S'), 'jdlive'=>(0xffcc001d,'京'),
      'kugoulive'=>(0xff0077c3,'K'), 'baidulive'=>(0xff284ddd,'度'),
      'sixroom'=>(0xffd04c33,'6'), '17live'=>(0xff252738,'17'),
      _=>(0xff4d5684,source.title.characters.take(1).toString()),
    };
    const glyphs={
      'bilibili':IconData(0xeabf,fontFamily:'AstraSites'),
      'twitch':IconData(0xf238,fontFamily:'AstraSites'),
      'youtube':IconData(0xf2d4,fontFamily:'AstraSites'),
      'tiktok':IconData(0xf372,fontFamily:'AstraSites'),
      'douyin':IconData(0xf372,fontFamily:'AstraSites'),
      'kick':IconData(0xf395,fontFamily:'AstraSites'),
      'steambroadcast':IconData(0xf190,fontFamily:'AstraSites'),
      'weibo':IconData(0xf2b9,fontFamily:'AstraSites'),
      'looklive':IconData(0xef8a,fontFamily:'AstraSites'),
      'iptv':Icons.live_tv,
      'kuaishou':Icons.movie_creation_outlined,
      'niconico':Icons.tv,
      'kugoulive':Icons.music_note,
    };
    final glyph=glyphs[source.id];
    return ExcludeSemantics(child:Container(
      width:20,height:20,alignment:Alignment.center,
      decoration:BoxDecoration(color:Color(color),borderRadius:BorderRadius.circular(5)),
      child:glyph==null?Padding(padding:const EdgeInsets.all(2),child:FittedBox(
        child:Text(mark,style:const TextStyle(fontSize:13,color:Colors.white,fontWeight:FontWeight.w700),
          textScaler:TextScaler.noScaling))):Icon(glyph,size:16,color:Colors.white),
    ));
  }
}

/// Shared by discovery, room search and categories. Keep the full source
/// selector within reach even when the horizontal list is scrolled.
class _SiteStrip extends StatelessWidget {
  const _SiteStrip(this.sites, this.current, this.select, {this.before,this.after,this.tv = false});
  final List<Source> sites;
  final String current;
  final ValueChanged<String> select;
  final Widget? before,after;
  final bool tv;
  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).colorScheme;
    Widget label(Source item) => Row(mainAxisSize:MainAxisSize.min,children:[
      _SiteBadge(item), const SizedBox(width:5),
      Text(item.title,style:TextStyle(fontWeight:item.id == current ? FontWeight.w700 : FontWeight.w500,
        color:item.id == current ? palette.primary : palette.onSurface)),
    ]);
    return Row(children:[
      if (before != null) before!,
      Expanded(child:SingleChildScrollView(
        scrollDirection:Axis.horizontal,
        child:Row(children:[for (final item in sites)
          Semantics(selected:item.id == current,child:InkWell(
            onTap:() => select(item.id),
            child:Container(
              constraints:const BoxConstraints(minHeight:46),
              padding:const EdgeInsets.symmetric(horizontal:10),
              decoration:BoxDecoration(border:Border(bottom:BorderSide(width:2,
                  color:item.id == current ? palette.primary : Colors.transparent))),
              alignment:Alignment.center,child:label(item),
            ),
          )),
        ]),
      )),
      if (tv)
        IconButton(tooltip:'全部平台',icon:const Icon(Icons.grid_view),onPressed:() async {
          final choice = await _tvSources(context,sites,current);
          if (context.mounted && choice != null) select(choice);
        })
      else PopupMenuButton<String>(
        tooltip:'切换平台', initialValue:current,
        icon:const Icon(Icons.expand_more),
        itemBuilder:(_) => [for (final item in sites)
          CheckedPopupMenuItem(value:item.id,checked:current == item.id,
            child:SingleChildScrollView(scrollDirection:Axis.horizontal,child:label(item)))],
        onSelected:select,
      ),
      if (after != null) after!,
    ]);
  }
}

class _Categories extends StatefulWidget {
  const _Categories(this.s,this.open,{super.key,this.startSaved=false});
  final bool startSaved;
  final Services s;
  final _RoomOpen open;
  @override
  State<_Categories> createState() => _CategoryState();
}

class _CategoryState extends State<_Categories> {
  late final _sites = _SiteOrder(widget.s).visible.whereType<AreaSource>().toList();
  late final _shelf = _AreaShelf(widget.s);
  late AreaSource _source;
  var _items = <_AreaLink>[];
  var _saved = <_AreaLink>[];
  final _selected = <String>{};
  int _generation = 0, _searchGeneration = 0;
  List<_AreaLink> _matches = [];
  bool _searching = false;
  bool _loading = false, _favorites = false, _manage = false;
  String _group = '', _keyword = '', _platform = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    _saved = _shelf.read();
    _favorites=widget.startSaved;
    if (_sites.isEmpty) {
      if (_saved.isNotEmpty) _source=_saved.first.site;
      _favorites=true;
      return;
    }
    final preferred = widget.s.library.preference('areaSource') ?? widget.s.library.preference('defaultSource');
    _source = _sites.where((e) => e.id == preferred).firstOrNull ?? _sites.first;
    if (!_favorites) _load();
  }

  @override
  void didUpdateWidget(_Categories old) {
    super.didUpdateWidget(old);
    if (widget.startSaved==old.startSaved) return;
    _generation++;
    _loading=false;
    _switchSaved(widget.startSaved || _sites.isEmpty);
    if (!_favorites) unawaited(_load());
  }

  Future<void> _load() async {
    final token = ++_generation;
    _searchGeneration++;
    _matches = [];
    _searching = false;
    final site = _source;
    setState(() {
      _loading = true;
      _items = [];
      _group = '';
      _error = null;
    });
    try {
      final categories = await site.categories();
      if (!mounted || token != _generation) return;
      final entries = [
        for (final row in categories.entries)
          if (row.value.trim().isNotEmpty && row.value.length <= 150 &&
              RegExp(r'^[\w,.-]{1,96}$').hasMatch(row.key))
            _AreaLink(site,row.key,row.value),
      ];
      setState(() {
        _items = entries;
        _group = entries.firstOrNull?.section ?? '';
        _loading = false;
      });
    } catch (error) {
      if (!mounted || token != _generation) return;
      setState(() {
        _error = error is Failure ? error.description : '分区加载失败';
        _loading = false;
      });
    }
  }

  void _switchSaved(bool value) => setState(() {
    _searchGeneration++;
    _searching = false;
    _matches = [];
    _favorites = value;
    _manage = false;
    _selected.clear();
    _keyword = '';
    _platform = '';
    _saved = _shelf.read();
  });

  Future<void> _open(_AreaLink link) async {
    if (_manage) {
      setState(() { if (!_selected.remove(link.key)) _selected.add(link.key); });
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder:(_) => _AreaRooms(widget.s,link,widget.open)));
    if (mounted) setState(() => _saved = _shelf.read());
  }

  Future<void> _find(String text) async {
    final active = _source;
    final ticket = ++_searchGeneration;
    final query = text.trim();
    setState(() {
      _keyword = query;
      _matches = [];
      _searching = false;
    });
    if (_favorites || active is! SearchableAreas || query.isEmpty) return;
    setState(() => _searching = true);
    try {
      final result = await active.searchAreas(query);
      if (!mounted || _searchGeneration != ticket) return;
      _matches = [for (final row in result.entries)
        if (row.value.isNotEmpty && row.value.length <= 100) _AreaLink(active,row.key,row.value)];
    } catch (_) {
      if (mounted && _searchGeneration == ticket) notice(context,'在线分区搜索暂不可用，已保留本地结果');
    } finally {
      if (mounted && _searchGeneration == ticket) setState(() => _searching = false);
    }
  }

  Future<void> _custom() async {
    final site = _source;
    final raw = await ask(context,'添加抖音分区','分区号,类型 或带分区参数的链接');
    if (!mounted || raw == null || raw.isEmpty) return;
    final url = Uri.tryParse(raw);
    String value = raw.replaceAll('，',',').replaceAll(' ','');
    if (url != null && ['live.douyin.com','www.douyin.com'].contains(url.host)) {
      final params = url.queryParameters;
      value = [params['partition'] ?? params['partition_id'] ?? '',params['partition_type'] ?? ''].join(',');
    }
    if (!RegExp(r'^\d{1,24},\d{1,5}$').hasMatch(value)) {
      notice(context,'请填写分区号和类型，用逗号分隔');
      return;
    }
    final existing = [..._items,..._saved].where((v) => v.site.id == site.id && v.code == value).firstOrNull;
    if (existing != null) { await _open(existing); return; }
    final title = await ask(context,'分区名称','填写名称方便日后查找');
    if (!mounted || title == null || title.isEmpty) return;
    if (title.length > 80) { notice(context,'分区名称过长'); return; }
    await _open(_AreaLink(site,value,'自定义 · ' + title));
  }

  Future<void> _remove() async {
    final items = _saved.where((v) => _selected.contains(v.key)).toList();
    if (items.isEmpty) return;
    final confirm = await showDialog<bool>(context:context,builder:(ctx) => AlertDialog(
      title:Text('取消关注所选的 ' + items.length.toString() + ' 个分区？'),
      content:const Text('不会影响已关注的主播。'),
      actions:[
        TextButton(onPressed:() => Navigator.pop(ctx,false),child:const Text('保留')),
        FilledButton(onPressed:() => Navigator.pop(ctx,true),child:const Text('取消关注')),
      ],
    ));
    if (!mounted || confirm != true) return;
    try {
      _shelf.change(items,false);
      _switchSaved(true);
    } catch (_) { notice(context,'分区保存失败'); }
  }

  Widget _categories(List<_AreaLink> choices) {
    if (!_favorites && (_loading || _searching) && choices.isEmpty) return const Center(child:CircularProgressIndicator());
    if (!_favorites && _error != null && _keyword.isEmpty) return Center(child:TextButton.icon(
      onPressed:_load,icon:const Icon(Icons.refresh),label:Text(_error! + '，点击重试'),
    ));
    if (choices.isEmpty) {
      return Center(child:Text(_keyword.isNotEmpty ? '没有匹配的分区' :
        _favorites ? '在分区房间页点关注，即可在这里查看' : '暂时没有分区'));
    }
    final bookmarked = {for (final v in _saved) v.key};
    return LayoutBuilder(builder:(ctx,box) {
      const gap = 9.0;
      final scaler = MediaQuery.textScalerOf(ctx);
      final width = math.max(1.0,box.maxWidth - 24);
      final count = (width / (width < 520 ? 103 : 166)).floor().clamp(1,9);
      final tileWidth = math.max(1.0,(width - gap * (count-1)) / count);
      return GridView.builder(
        key:ValueKey((_favorites,_source.id,_group,_platform,_keyword)),
        padding:const EdgeInsets.fromLTRB(12,8,12,32),
        gridDelegate:SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount:count,crossAxisSpacing:gap,mainAxisSpacing:gap,
          mainAxisExtent:tileWidth / 1.63 + 14 + scaler.scale(13)*1.65 + (_favorites ? scaler.scale(11)*1.65 : 0),
        ),
        itemCount:choices.length,
        itemBuilder:(_,i) {
          final item = choices[i];
          return _RoomFocus(key:ValueKey(item.key),child:Stack(fit:StackFit.expand,children:[
            AreaTile(area:item.tile,index:i,showPlatform:_favorites,selecting:_manage,
              selected:_selected.contains(item.key),onTap:() => _open(item)),
            if (_favorites)
              Positioned(left:6,top:6,child:IgnorePointer(child:DecoratedBox(
                decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(7)),
                child:Padding(padding:const EdgeInsets.all(2),child:_SiteBadge(item.site))))),
            if (!_favorites && bookmarked.contains(item.key))
              const Positioned(right:6,top:5,child:IgnorePointer(child:Icon(Icons.favorite,
                  color:Colors.white,size:17,semanticLabel:'已关注'))),
          ]));
        },
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_sites.isEmpty && _saved.isEmpty) {
      return const Center(child:Text('已显示的平台暂无分区，请在平台显示与排序中选择其他平台'));
    }
    final groups = <String>{for (final a in _items) a.section};
    final names = {for (final a in _saved) a.site.id:a.site.title};
    final platforms=<String,String>{
      for(final id in _SiteOrder(widget.s).shown) if (names.containsKey(id)) id:names[id]!,
      ...names,
    };
    final shown = (_favorites ? _saved : _items).where((v) {
      if (_favorites && _platform.isNotEmpty && _platform != v.site.id) return false;
      if (_keyword.isNotEmpty) return (v.label + ' ' + v.code).toLowerCase().contains(_keyword.toLowerCase());
      return _favorites || v.section == _group;
    }).toList();
    if (!_favorites && _keyword.isNotEmpty) {
      final known = shown.map((item) => item.key).toSet();
      shown.addAll(_matches.where((v) => known.add(v.key)));
    }
    final controls = Row(mainAxisSize:MainAxisSize.min,children:[
      if (!_manage)
        IconButton(tooltip:'搜索分区',icon:const Icon(Icons.search),onPressed:() async {
          final result = await ask(context,'搜索分区','名称或编号',initial:_keyword);
          if (mounted && result != null) await _find(result);
        }),
      if (!_favorites && _sites.isNotEmpty && _source.id == 'douyin')
        IconButton(tooltip:'手动添加抖音分区',icon:const Icon(Icons.add),onPressed:_custom),
      if (!_favorites)
        IconButton(tooltip:'刷新分区',icon:const Icon(Icons.refresh),onPressed:_loading ? null : _load),
    ]);
    return Column(children:[
        if (_favorites)
          Row(children:[
            if (_sites.isNotEmpty && !widget.startSaved) IconButton(tooltip:'全部分区',onPressed:() => _switchSaved(false),icon:const Icon(Icons.arrow_back)),
            Expanded(child:Text(_manage ? '已选 ' + _selected.length.toString() : '关注的分区',
                overflow:TextOverflow.ellipsis,maxLines:1,style:Theme.of(context).textTheme.titleMedium)),
            if (_manage) IconButton(tooltip:'取消关注',onPressed:_selected.isEmpty ? null : _remove,
                icon:const Icon(Icons.heart_broken_outlined)),
            if (_saved.isNotEmpty)
              TextButton(onPressed:() => setState(() { _manage = !_manage; _selected.clear(); }),
                  child:Text(_manage ? '完成' : '管理')),
            controls,
          ])
        else
          AstraHomeHeader(child:_SiteStrip(_sites,_source.id,(id) {
            if (id == _source.id) return;
            _source = _sites.firstWhere((e) => e.id == id);
            _keyword = '';
            widget.s.library.setPreference('areaSource',id);
            _load();
          },tv:widget.s.televisionLayout,before:IconButton(tooltip:'关注的分区',onPressed:() => _switchSaved(true),
              icon:const Icon(Icons.favorite_border)),after:controls)),
        if (_keyword.isNotEmpty)
          Align(alignment:Alignment.centerLeft,child:Padding(padding:const EdgeInsets.symmetric(horizontal:12),
            child:InputChip(label:Text(_keyword,maxLines:1,overflow:TextOverflow.ellipsis),
              onDeleted:() => _find('')))),
        if (_searching) const LinearProgressIndicator(minHeight:2),
        if (_favorites ? platforms.isNotEmpty : groups.length > 1 && _keyword.isEmpty)
          SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
            for (final e in (_favorites ? {'':'全部',...platforms} : {for (final g in groups) g:g}).entries)
              Padding(padding:const EdgeInsets.symmetric(horizontal:4), child:ChoiceChip(
                selected:(_favorites ? _platform : _group) == e.key,
                avatar:_favorites && e.key.isNotEmpty
                    ? _SiteBadge(_saved.firstWhere((a)=>a.site.id==e.key).site) : null,
                label:Text(e.value),showCheckmark:false,
                onSelected:(_) => setState(() {
                  if (_favorites) { _platform = e.key; } else { _group = e.key; }
                  _selected.clear();
                }),
              )),
          ])),
        Expanded(child:_categories(shown)),
      ]);
  }

  bool back() {
    if (_manage) {
      _switchSaved(true);
    } else if (_keyword.isNotEmpty) {
      _find('');
    } else if (_favorites && !widget.startSaved && _sites.isNotEmpty) {
      _switchSaved(false);
    } else {
      return false;
    }
    return true;
  }
}

class _AreaRooms extends StatefulWidget {
  const _AreaRooms(this.services,this.link,this.open);
  final Services services;
  final _AreaLink link;
  final _RoomOpen open;
  @override
  State<_AreaRooms> createState() => _AreaRoomsState();
}

class _AreaRoomsState extends State<_AreaRooms> {
  late final _shelf = _AreaShelf(widget.services);
  late bool _followed = _shelf.contains(widget.link);
  final _browser = GlobalKey<_BrowserState>();
  void _change() {
    try {
      _shelf.change([widget.link],!_followed);
      setState(() => _followed = !_followed);
    } catch (e) { notice(context,e is Failure ? e.description : '保存分区失败'); }
  }

  @override
  Widget build(BuildContext context) {
    final link = widget.link;
    return Scaffold(
      appBar:AppBar(title:Text(link.title,maxLines:1,overflow:TextOverflow.ellipsis),
        actions:[
          IconButton(tooltip:_followed ? '取消关注分区' : '关注分区',onPressed:_change,
              icon:Icon(_followed ? Icons.favorite : Icons.favorite_border)),
          IconButton(tooltip:'刷新',onPressed:() => _browser.currentState?.load(),icon:const Icon(Icons.refresh)),
        ]),
      body:SafeArea(child:_Browser(widget.services,widget.open,key:_browser,area:link)),
    );
  }
}
