part of '../astra_presentation.dart';

/// Source identity and the platform's opaque category ID are both required.
/// The same title can appear under different providers or parent categories.
class _AreaLink {
  _AreaLink(AreaSource site,String code,String label,{String areaType=''})
      : this._(site,DirectoryArea(site.id,code,areaType),label);
  _AreaLink._(this.site,this.address,this.label,{this.gameId='',this.picture});
  final DirectoryArea address;
  final Uri? picture;
  factory _AreaLink.entry(AreaSource site,Map<String,String> labels,MapEntry<String,String> entry) {
    final catalog=labels is AreaLabels?labels:null;
    final address=DirectoryArea(site.id,entry.key,catalog?.types[entry.key]??'')
        .withYoutubeReference(catalog?.references[entry.key]);
    final game=site.id=='twitch'?catalog?.gameIds[entry.key]:null;
    return _AreaLink._(site,address,entry.value,
        gameId:game!=null && game!=address.code &&
            DirectoryArea.twitchNumber({'legacyGameId':game})==game?game:'',
        picture:catalog?.artwork[entry.key]);
  }
  // The first label and its position win. A later page may supply missing
  // routing information or artwork for exactly the same category.
  _AreaLink enrich(_AreaLink other) {
    if (key!=other.key) return this;
    final updated=address.withYoutubeReference(other.address.youtubeReference);
    final game=gameId.isEmpty?other.gameId:gameId;
    return _AreaLink._(site,updated,label,gameId:game,picture:picture??other.picture);
  }
  final String gameId;
  bool get missingSlug=>site.id=='twitch' && gameId==code;
  String get code=>address.code;
  String get route=>address.route;
  String get areaType=>address.type;
  static _AreaLink? fromRoom(Services services, Room room) {
    final code = room.areaId;
    if ((code=='0' && !const {'cc','showroom','kilakila','xiaohongshu'}.contains(room.id.source)) || !DirectoryArea(room.id.source,code).valid) return null;
    final site = services.catalog.all.whereType<AreaSource>()
        .where((s) => s.id == room.id.source).firstOrNull;
    if (site == null) return null;
    if (site is ChannelLabels) {
      final title=site.channelLabel(code);
      if (title==null || title.trim().isEmpty) return null;
      return _AreaLink(site,code,title);
    }
    final label=DirectoryArea.single[site.id]?.label ?? DirectoryArea.sections[site.id]?.labels[code];
    final fallback=site.id=='youtube'?'YouTube Live':'分区 '+code;
    return _AreaLink(site,code,label??(room.group.isNotEmpty?room.group:fallback));
  }
  final AreaSource site;
  final String label;
  String get key => address.key;
  String get section => label.contains(' · ') ? label.split(' · ').first : '全部';
  String get title => label.contains(' · ') ? label.split(' · ').skip(1).join(' · ') : label;
  bool matches(List<String> terms,Iterable<String>? tags) {
    final value=[label,code,gameId,route,...?tags].join(' ').toLowerCase();
    return terms.every(value.contains);
  }
  Json get data => {'source':site.id,'code':code,'name':label,
    if(address.youtubeReference.isNotEmpty) 'youtubeReference':address.youtubeReference,
    if(site.id=='twitch') 'shortName':missingSlug?'':code,
    if(gameId.isNotEmpty) 'legacyGameId':gameId,
    if(areaType.isNotEmpty) 'areaType':areaType,
    if(label.contains(' · ')) 'typeName':section};
  Room? get target {
    final source=site;
    return source is RoomAreaSource ? source.roomForArea(code) : null;
  }
  LiveArea get tile => LiveArea(id:key,name:title,platform:site.title,
      mark:address.officialPage==null?_short(title):'官网');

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

  Map<int,_AreaLink> _stored(List saved) {
    final sites = {for (final site in services.catalog.all.whereType<AreaSource>()) site.id:site};
    final valid=<int,Json>{};
    var count=0;
    for (var i=0;i<saved.length && count<2048;i++) {
      final row=saved[i];
      if (row is! Json) continue;
      count++;
      final title=row['name'];
      if (!sites.containsKey(row['source']) || row['code'] is! String ||
          title is! String || title.trim().isEmpty || title.length>150) continue;
      valid[i]=row;
    }
    final games=TwitchAreaIndex(valid.values.where((row)=>row['source']=='twitch'));
    final result=<int,_AreaLink>{};
    for (final entry in valid.entries) {
      final site=sites[entry.value['source']]!;
      final row=site.id=='twitch'?games.enrich(entry.value):entry.value;
      final address=DirectoryArea.stored(site.id,row);
      if (!address.valid) continue;
      result[entry.key]=_AreaLink._(site,address,row['name'] as String,
          gameId:site.id=='twitch'?DirectoryArea.twitchNumber(row):'');
    }
    return result;
  }

  List<_AreaLink> read() {
    final saved = services.library.preference('savedAreas');
    if (saved is! List) return [];
    final result = <String,_AreaLink>{};
    for (final link in _stored(saved).values) {
      result[link.key]=result[link.key]?.enrich(link)??link;
    }
    return result.values.toList();
  }

  bool contains(_AreaLink item) => read().any((v) => item.key == v.key);

  // Only store a public address/number once the catalog has proven the
  // relationship. Retain the user's label, order and any unknown fields.
  void learn(AreaSource site,Map<String,String> labels) {
    if (labels is! AreaLabels) return;
    final youtube=site.id=='youtube' && labels.references.isNotEmpty;
    final twitch=site.id=='twitch' && labels.gameIds.isNotEmpty;
    if (!youtube && !twitch) return;
    final store=services.library;
    final saved=store.preference('savedAreas');
    final rows=saved is List?saved:const [];
    final games=twitch?TwitchAreaIndex.directory(labels,rows.take(2048).whereType<Json>()):null;
    List<Object?>? next;
    for (var index=0;index<rows.length && index<2048;index++) {
      final row=rows[index];
      if (row is! Json || row['source']!=site.id || row['code'] is! String) continue;
      final area=DirectoryArea.stored(site.id,row);
      if (!area.valid) continue;
      final Json changed;
      if (games!=null) {
        final filled=games.enrich(row);
        if (identical(filled,row)) continue;
        final address=DirectoryArea.stored(site.id,filled);
        final number=DirectoryArea.twitchNumber(filled);
        if (number.isEmpty || labels.gameIds[address.code]!=number || address.code==number) continue;
        changed={...row,'code':address.code,'legacyGameId':number,'shortName':address.code};
      } else {
        if (area.youtubeReference.isNotEmpty || !labels.containsKey(area.code)) continue;
        final address=area.withYoutubeReference(labels.references[area.code]);
        if (address.youtubeReference.isEmpty) continue;
        changed={...row,'youtubeReference':address.youtubeReference};
      }
      next??=List<Object?>.of(rows);
      next[index]=changed;
    }
    try {
      if (next!=null) _write(saved,next);
      AutoFallback.learnDirectory(store,site.id,labels);
    } on Object {
      // A concurrent edit wins. The current page still has its own address.
    }
  }
  void change(Iterable<_AreaLink> items, bool follow) {
    final all = services.library.preference('savedAreas');
    final original=all is List?all:const [];
    final links=_stored(original);
    final selected={for(final item in items) item.key:item};
    final kept=<String>{};
    final richer=<String,_AreaLink>{};
    for (final link in [...links.values,...selected.values]) {
      richer[link.key]=richer[link.key]?.enrich(link)??link;
    }
    final next=<Object?>[];
    for (var i=0;i<original.length;i++) {
      final link=links[i];
      if (link==null) {
        // Preserve unknown or newer client records without making them visible.
        next.add(original[i]);
        continue;
      }
      if ((!follow && selected.containsKey(link.key)) || !kept.add(link.key)) continue;
      final complete=richer[link.key]!;
      if (link.site.id=='twitch') {
        next.add({...(original[i] as Json),...complete.data});
      } else if (link.site.id=='youtube' && complete.address.youtubeReference.isNotEmpty) {
        next.add({...(original[i] as Json),'youtubeReference':complete.address.youtubeReference});
      } else {
        next.add(original[i]);
      }
    }
    if (follow) {
      for (final item in selected.values) {
        if (kept.add(item.key)) next.add(item.data);
      }
    }
    if (next.length > 2048 && next.length>original.length) {
      throw const Failure(Problem.unavailable,'已达到关注分区上限');
    }
    _write(all,next);
  }

  void _write(Object? before,List<Object?> next) {
    if (!replacePreferenceGroup(services.library,{'savedAreas':before},{'savedAreas':next})) {
      throw const Failure(Problem.cancelled,'分区已在其他窗口修改，请刷新后重试');
    }
  }

  _AreaLink rename(_AreaLink item,String raw) {
    final name=raw.trim();
    if (name.isEmpty || name.length>60 || name.contains('://') || RegExp(r'[\x00-\x1f]').hasMatch(name)) {
      throw const Failure(Problem.malformed,'请输入 1 至 60 字的本地名称');
    }
    final original=services.library.preference('savedAreas');
    if (original is! List) throw const Failure(Problem.cancelled,'分区已取消关注');
    final next=List<Object?>.of(original);
    final entry=_stored(original).entries.where((e)=>e.value.key==item.key).firstOrNull;
    if (entry==null || entry.value.label!=item.label) {
      throw const Failure(Problem.cancelled,'分区已发生变更，请刷新后重试');
    }
    final index=entry.key;
    final prefix=item.label.contains(' · ')?item.section+' · ':'';
    final label=prefix.length+name.length<=150?prefix+name:name;
    final address=entry.value.address.withYoutubeReference(item.address.youtubeReference);
    next[index]={...(next[index] as Json),'name':label,
      if(address.youtubeReference.isNotEmpty) 'youtubeReference':address.youtubeReference};
    _write(original,next);
    return _AreaLink._(item.site,address,label,gameId:entry.value.gameId,picture:item.picture);
  }
}

// The card menu and the room grid must operate on the same saved key,
// even for aliases and for entries that go directly to an event or room.
Future<void> _toggleArea(BuildContext context,Services s,_AreaLink item) async {
  final shelf=_AreaShelf(s);
  _AreaLink? current()=>shelf.read().where((entry)=>entry.key==item.key).firstOrNull;
  final before=current();
  if (before==null && item.missingSlug) return;
  final link=before??item;
  final answer=await _systemChoice(context,s.televisionLayout,
      before==null?'关注此分区？':'取消关注此分区？',['返回',before==null?'确认关注':'取消关注'],
      info:link.site.title+' · '+link.title+' · '+link.code);
  if (!context.mounted || answer!=1) return;
  try {
    if (before?.label!=current()?.label) {
      notice(context,'分区已发生变更，请刷新后重试');
      return;
    }
    shelf.change([link],before==null);
  } catch (error) {
    notice(context,error is Failure?error.description:'保存分区失败');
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
    return AstraSiteMark(image(source.id)!, size: 20, fallback: (_) => _fallback());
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
// A restored selection or a selection from the platform picker may lie
// beyond the visible portion of the horizontal strip.
class _SelectedAreaLabel extends StatefulWidget {
  const _SelectedAreaLabel(this.child);
  final Widget child;
  @override
  State<_SelectedAreaLabel> createState()=>_SelectedAreaLabelState();
}

class _SelectedAreaLabelState extends State<_SelectedAreaLabel> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(Scrollable.ensureVisible(context,alignment:.5));
    });
  }
  @override
  Widget build(BuildContext context)=>widget.child;
}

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
          Semantics(key:ValueKey(item.id),selected:item.id==current,child:InkWell(
            autofocus:tv && current==item.id,
            onTap:()=>select(item.id),
            child:Container(
              constraints:const BoxConstraints(minHeight:46),
              padding:const EdgeInsets.symmetric(horizontal:10),
              decoration:BoxDecoration(border:Border(bottom:BorderSide(width:2,
                  color:item.id == current ? palette.primary : Colors.transparent))),
              alignment:Alignment.center,child:item.id==current?_SelectedAreaLabel(label(item)):label(item),
            ),
          )),
        ]),
      )),
      if (tv)
        IconButton(tooltip:'全部平台',icon:const Icon(AstraIcons.area),onPressed:() async {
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

/// A visit owns its pages. Replacing or evicting it retires delayed
/// searches. A late page may only extend the group that requested it.
final class _AreaRun {
  _AreaRun(this.next);
  AreaNext? next;
  final links=<String,_AreaLink>{};
  final tags=<String,Set<String>>{};
  bool loading=false;
  String? error;
  void merge(AreaSource site,AreaPage page) {
    for (final item in page.index.categories.entries) {
      if (item.value.trim().isEmpty || item.value.length>150 ||
          !DirectoryArea(site.id,item.key).valid) continue;
      final link=_AreaLink.entry(site,page.index.categories,item);
      links[link.key]=links[link.key]?.enrich(link)??link;
      final names=page.index.groups[item.key];
      if (names!=null) (tags[link.key]??=<String>{}).addAll(names);
    }
    next=page.next;
  }
}

final class _AreaPages {
  final AreaArtwork? artwork;
  final _AreaShelf? shelf;
  _AreaPages(this.site,this.catalog,this.changed,{this.artwork,this.shelf})
      : _language=_catalogLanguage(site),_profile=shelf?.services.catalog.profileRevision?.call(site.id) {
    _active=_AreaRun(null)..merge(site,catalog.first);
    shelf?.learn(site,catalog.first.index.categories);
    _groups['']=_active;
  }
  final AreaSource site;
  final AreaCatalog catalog;
  final int? _profile;
  final String _language;
  VoidCallback? changed;
  final _groups=<String,_AreaRun>{};
  final _positions=PageStorageBucket();
  late _AreaRun _active;
  String _group='',_word='';
  bool _disposed=false;
  Timer? _timer;

  bool get hasNext=>_active.next!=null;
  bool get pending=>_active.loading || _timer!=null;

  void dispose() {
    _disposed=true;
    changed=null;
    _timer?.cancel();
    _groups.clear();
    _visible=null;
  }

  void select(String group,String word,{bool debounce=false}) {
    if (_disposed || (group==_group && word==_word)) return;
    _timer?.cancel();
    _timer=null;
    _visible=null;
    _word=word;
    _group=group;
    if (word.isNotEmpty) {
      _active=_AreaRun(()=>catalog.find(word));
    } else {
      _active=_groups.putIfAbsent(group,()=>_AreaRun(()=>catalog.byTag(group)));
      if (_active.links.isNotEmpty || _active.error!=null || !hasNext) return;
    }
    if (debounce && word.isNotEmpty) {
      _timer=Timer(const Duration(milliseconds:350),() {
        _timer=null;
        unawaited(more());
      });
    } else {
      unawaited(more(notifyStart:false));
    }
  }

  // A focus move, theme change or loading spinner can rebuild the entire
  // picker. Reuse the filtered snapshot until selection or data changes.
  List<_AreaLink>? _visible;
  List<_AreaLink> visible()=>_visible??=_collect();

  List<_AreaLink> _collect() {
    final run=_active;
    if (_word.isEmpty) return run.links.values.toList(growable:false);
    final terms=_word.toLowerCase().split(RegExp(r'\s+'));
    // Keep local results even when online search is unavailable. A game
    // returned by several search terms still has a single bookmark key.
    final result=<String,_AreaLink>{};
    for (final cached in _groups.values) {
      for (final item in cached.links.values) {
        final tags=cached.tags[item.key];
        if (item.matches(terms,tags)) {
          result[item.key]=result[item.key]?.enrich(item)??item;
        }
      }
    }
    for (final item in run.links.values) {
      result[item.key]=result[item.key]?.enrich(item)??item;
    }
    return result.values.toList(growable:false);
  }

  Future<void> more({bool notifyStart=true}) async {
    final run=_active,fetch=_active.next;
    if (_disposed || pending || fetch==null || changed==null ||
        _profile!=shelf?.services.catalog.profileRevision?.call(site.id)) return;
    run.loading=true;
    run.error=null;
    if (notifyStart) changed?.call();
    try {
      final page=await fetch().timeout(const Duration(seconds:18));
      if (!_disposed) {
        if (_profile!=shelf?.services.catalog.profileRevision?.call(site.id)) {
          throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
        }
        if (_language!=_catalogLanguage(site)) {
          throw const Failure(Problem.cancelled,'语言已切换，请重新刷新');
        }
        run.merge(site,page);
        _visible=null;
        // A local YouTube filter may have expanded the backing directory
        // while reading the next shelf. Rejoin the full snapshot with its
        // own cursor, never the keyword's continuation. A late result from
        // a discarded search cannot overwrite a newer search or refresh.
        final active=identical(run,_active);
        final discovered=page.discovered;
        if (active && discovered!=null && _word.isNotEmpty) {
          final home=_groups['']!;
          home.merge(site,discovered);
          home.error=null;
        }
        if (active || _groups.containsValue(run)) {
          final entries=active && discovered!=null?discovered.index.categories:page.index.categories;
          artwork?.learn(site.id,entries);
          shelf?.learn(site,entries);
        }
      }
    } catch (error) {
      run.error=error is Failure?error.description:'分区加载失败';
    } finally {
      run.loading=false;
      if (!_disposed && identical(run,_active)) changed?.call();
    }
  }

  Key get scrollKey=>PageStorageKey((_group,_word));

  Widget watch(Widget child) {
    final run=_active;
    return PageStorage(bucket:_positions,child:NotificationListener<ScrollNotification>(onNotification:(event) {
      final metrics=event.metrics;
      if (run.next!=null && event.depth==0 && event is ScrollUpdateNotification &&
          metrics.axis==Axis.vertical && (event.scrollDelta??0)>0 &&
          metrics.extentAfter<280 && run.error==null && !pending) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!_disposed && changed!=null && identical(run,_active) && run.error==null && !pending) {
            unawaited(more());
          }
        });
      }
      return false;
    },child:child));
  }

  /// Remains reachable by D-pad and keyboard even on a short first page.
  Widget tail(BuildContext context) {
    if (pending) return Semantics(liveRegion:true,label:ClientWords.of(context,'正在加载分区'),
      child:const Center(child:AstraActivity()));
    final error=_active.error;
    final button=TextButton.icon(
      onPressed:()=>unawaited(more()),
      icon:Icon(error==null?Icons.expand_more:AstraIcons.refresh),
      label:Text(ClientWords.of(context,error==null?'加载更多':'重试'),maxLines:2,overflow:TextOverflow.ellipsis),
    );
    return Center(child:error==null?button:Tooltip(message:ClientWords.of(context,error),child:button));
  }
}

// Home tabs can be rebuilt from scratch. Keep a small per-client history
// of catalogues without keeping their widget callbacks or focus trees.
final class _AreaVisits {
  static final _clients=Expando<_AreaVisits>();
  static _AreaVisits of(Services s)=>_clients[s]??=_AreaVisits();
  final positions=PageStorageBucket();
  String platform='',filter='';
  final entries=<String,({
    Source site,int? revision,String language,List<_AreaLink> items,Map<String,Set<String>> tags,
    String group,String word,List<_AreaLink> matches,bool searching,_AreaPages? pages,
  })>{};
}

class _CategoryState extends State<_Categories> with _MobilePath<_Categories> {
  late final _visits=_AreaVisits.of(widget.s);
  bool _loaded=false;
  String _language='';
  int? _profile;
  _AreaPages? _pages;
  List<Source> _visibleAreas()=>_SiteOrder(widget.s).visible
      .where((site)=>site is AreaSource || site.id=='iptv').toList();
  late List<Source> _sites=_visibleAreas();
  final _grid=ScrollController();
  @override
  void dispose() {
    _leave();
    _grid.dispose();
    super.dispose();
  }
  late final _shelf = _AreaShelf(widget.s);
  late final _artwork=AreaArtwork.of(widget.s.library);
  late Source _source;
  var _items = <_AreaLink>[];
  Map<String,Set<String>> _areaTags=const {};
  var _saved = <_AreaLink>[];
  final _selected = <String>{};
  int _generation = 0, _searchGeneration = 0;
  List<_AreaLink> _matches = [];
  bool _searching = false;
  bool _loading = false, _favorites = false, _manage = false;
  String _group = '', _keyword = '', _platform = '';
  String? _error;

  void _leave() {
    _clearPath();
    _generation++;
    _searchGeneration++;
    if (_favorites) {
      _visits.platform=_platform;
      _visits.filter=_keyword;
    } else if (_loaded && _language==_catalogLanguage(_source) &&
        _profile==widget.s.catalog.profileRevision?.call(_source.id)) {
      final entries=_visits.entries;
      _pages?.changed=null;
      entries.remove(_source.id)?.pages?.dispose();
      if (entries.length>=5) entries.remove(entries.keys.first)?.pages?.dispose();
      entries[_source.id]=(site:_source,revision:_profile,language:_language,items:_items,tags:_areaTags,
        group:_group,word:_keyword,matches:_matches,searching:_searching,pages:_pages);
    } else {
      _pages?.dispose();
    }
    _pages=null;
    _loaded=false;
    _items=[];
    _areaTags=const {};
    _matches=[];
    _group='';
    _keyword='';
    _error=null;
    _loading=_searching=false;
  }

  void _pageChanged() {
    if (!mounted || _favorites || _checkLanguage()) return;
    setState(() {
      if (!_manage && (_source.id=='youtube' || _source.id=='twitch')) _readSaved();
    });
  }

  void _enter() {
    if (_favorites) {
      _platform=_visits.platform;
      _keyword=_visits.filter;
      _readSaved();
      return;
    }
    _language=_catalogLanguage(_source);
    final prior=_visits.entries.remove(_source.id);
    if (prior==null || !identical(_source,prior.site) ||
        prior.revision!=widget.s.catalog.profileRevision?.call(_source.id)) {
      prior?.pages?.dispose();
      unawaited(_load());
      return;
    }
    if (prior.language!=_language) {
      prior.pages?.dispose();
      _keyword=prior.word;
      if (_source.id=='twitch') _group=prior.group;
      unawaited(_load());
      return;
    }
    _loaded=true;
    _profile=prior.revision;
    _items=prior.items;
    _areaTags=prior.tags;
    _matches=prior.matches;
    _group=prior.group;
    _keyword=prior.word;
    _pages=prior.pages;
    _pages?.changed=_pageChanged;
    _readSaved();
    if (prior.searching) unawaited(_find(_keyword));
  }

  @override
  void initState() {
    super.initState();
    _observeAccounts(widget.s.catalog,_accountChanged);
    _saved = _shelf.read();
    _favorites=widget.startSaved;
    if (_sites.isEmpty) {
      if (_saved.isNotEmpty) _source=_saved.first.site;
      _favorites=true;
      _enter();
      return;
    }
    final preferred = widget.s.library.preference('areaSource') ?? widget.s.library.preference('defaultSource');
    _source = _sites.where((e) => e.id == preferred).firstOrNull ?? _sites.first;
    _enter();
  }

  @override
  void didUpdateWidget(_Categories old) {
    super.didUpdateWidget(old);
    final wasEmpty=_sites.isEmpty;
    final previous=wasEmpty?null:_source;
    _sites=_visibleAreas();
    final changed=widget.startSaved!=old.startSaved;
    final saved=_sites.isEmpty || (changed || wasEmpty ? widget.startSaved : _favorites);
    final moved=!saved && !_sites.contains(previous);
    if (saved!=_favorites || moved) _leave();
    if (_sites.isNotEmpty && !_sites.contains(previous)) {
      final preferred=widget.s.library.preference('areaSource')??widget.s.library.preference('defaultSource');
      _source=_sites.where((site)=>site.id==preferred).firstOrNull??_sites.first;
    }
    if (saved!=_favorites || moved) {
      _manage=false;
      _selected.clear();
      _favorites=saved;
      _enter();
    } else if (changed) {
      _switchSaved(saved);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    Localizations.maybeLocaleOf(context);
    _checkLanguage();
  }

  bool _checkLanguage() {
    if (_favorites || _sites.isEmpty || _language==_catalogLanguage(_source)) return false;
    _invalidateCatalog(_source.id,languageChanged:true);
    return true;
  }

  void _accountChanged(String site)=>_invalidateCatalog(site,languageChanged:false);

  void _invalidateCatalog(String site,{required bool languageChanged}) {
    _visits.entries.remove(site)?.pages?.dispose();
    if (_favorites || _sites.isEmpty || _source.id!=site || site=='iptv') return;
    final revision=++_generation;
    _searchGeneration++;
    _clearPath();
    setState(() {
      final tag=languageChanged && site=='twitch'?_group:'';
      _discardCatalog();
      _language=_catalogLanguage(_source);
      _group=tag;
      _loading=_searching=false;
      _error=languageChanged?'语言已切换，请重新刷新':'账号已更改，请刷新列表';
    });
    _whenVisible(() {
      if (revision==_generation && !_favorites && !_loading) unawaited(_load());
    });
  }

  void _discardCatalog() {
    _pages?.dispose();
    _pages=null;
    _loaded=false;
    _items=[];
    _matches=[];
    _areaTags=const {};
    _group='';
  }

  Future<void> _load() async {
    final token = ++_generation;
    final site = _source;
    final revision=widget.s.catalog.profileRevision?.call(site.id);
    if (_loaded && (_profile!=revision || _language!=_catalogLanguage(site))) _discardCatalog();
    _language=_catalogLanguage(site);
    _searchGeneration++;
    _searching = false;
    setState(() {
      _loading = site is AreaSource;
      _error = null;
    });
    if (site is! AreaSource) return;
    try {
      final path=await _checkPath(widget.s.catalog);
      if (!mounted || token!=_generation || _checkLanguage()) return;
      if (path==DataPath.offline) {
        _retryOnline=(){
          if (mounted && token==_generation && !_favorites && !_loading &&
              revision==widget.s.catalog.profileRevision?.call(site.id)) unawaited(_load());
        };
        throw const Failure(Problem.transport,'设备当前离线，恢复连接后请重试');
      }
      final paged=site is PagedAreas?await site.openAreas():null;
      final AreaIndex catalog=paged?.first.index??(site is GroupedAreas
          ?await site.groupedCategories()
          :(categories:await site.categories(),groups:const <String,Set<String>>{}));
      final categories=catalog.categories;
      if (!mounted || token != _generation || _checkLanguage()) return;
      if (revision!=widget.s.catalog.profileRevision?.call(site.id)) {
        throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
      }
      _artwork.learn(site.id,categories);
      final entries = [
        for (final row in categories.entries)
          if (row.value.trim().isNotEmpty && row.value.length <= 150 &&
              DirectoryArea(site.id,row.key).valid)
            _AreaLink.entry(site,categories,row),
      ];
      // Keep the selected parent across reordering and label changes.
      final parent=_items.where((a)=>a.section==_group && a.areaType.isNotEmpty)
          .firstOrNull?.areaType;
      final renamed=parent==null?const <String>{}:{
        for (final item in entries) if (item.areaType==parent) item.section,
      };
      final group=paged!=null?(paged.tags.containsKey(_group)?_group:''):
          renamed.length==1?renamed.single:
          (entries.any((a)=>a.section==_group) || catalog.groups.values.any((tags)=>tags.contains(_group))
              ?_group:entries.firstOrNull?.section??'');
      final next=paged==null?null:_AreaPages(site,paged,_pageChanged,artwork:_artwork,shelf:_shelf);
      _pages?.dispose();
      setState(() {
        _loaded=true;
        _profile=revision;
        _items = entries;
        _areaTags=catalog.groups;
        _group=group;
        _pages=next;
        next?.select(_group,_keyword);
        _readSaved();
        _loading = false;
      });
      if (next==null && _keyword.isNotEmpty && site is SearchableAreas) {
        unawaited(_find(_keyword));
      }
    } catch (error) {
      if (!mounted || token != _generation || _checkLanguage()) return;
      setState(() {
        if (revision!=widget.s.catalog.profileRevision?.call(site.id)) _discardCatalog();
        _error = error is Failure ? error.description : '分区加载失败';
        _loading = false;
      });
    }
  }

  void _switchSaved(bool value) => setState(() {
    final switching=value!=_favorites;
    if (switching) _leave();
    _manage = false;
    _selected.clear();
    _favorites=value;
    if (switching) _enter();
    else _readSaved();
  });

  bool _openingSpecial=false;
  void _readSaved() {
    _saved=_shelf.read();
    if (_platform.isNotEmpty && !_saved.any((item)=>item.site.id==_platform)) _platform='';
    final present=_saved.map((item)=>item.key).toSet();
    _selected.retainAll(present);
    if (present.isEmpty) _manage=false;
  }

  Future<void> _toggle(_AreaLink item) async {
    if (_manage || !mounted || ModalRoute.isCurrentOf(context)==false) return;
    await _toggleArea(context,widget.s,item);
    if (mounted) setState(_readSaved);
  }

  Future<void> _open(_AreaLink link) async {
    if (_manage) {
      setState(() { if (!_selected.remove(link.key)) _selected.add(link.key); });
      return;
    }
    if (_openingSpecial) return;
    final token=_generation;
    _openingSpecial=link.address.officialPage!=null;
    try {
      await _visitArea(context,widget.s,link,widget.open,current:()=>token==_generation);
    } finally {
      _openingSpecial=false;
    }
    if (mounted) setState(_readSaved);
  }

  Future<void> _find(String text) async {
    final ticket = ++_searchGeneration;
    final query = text.trim();
    setState(() {
      _keyword = query;
      if (!_favorites) _pages?.select(_group,query);
      _matches = [];
      _searching = false;
    });
    if (_favorites || _pages!=null || query.isEmpty) return;
    final active = _source;
    if (active is! SearchableAreas || _loading) return;
    final revision=widget.s.catalog.profileRevision?.call(active.id);
    setState(() => _searching = true);
    try {
      final result = await active.searchAreas(query);
      if (!mounted || _searchGeneration != ticket ||
          revision!=widget.s.catalog.profileRevision?.call(active.id)) return;
      _matches = [for (final row in result.entries)
        if (row.value.isNotEmpty && row.value.length<=150 && DirectoryArea(active.id,row.key).valid)
          _AreaLink.entry(active,result,row)];
    } catch (_) {
      if (mounted && _searchGeneration == ticket) notice(context,'在线分区搜索暂不可用，已保留本地结果');
    } finally {
      if (mounted && _searchGeneration == ticket) setState(() => _searching = false);
    }
  }

  RoomPartitionSource? get _customSource=>_sites.whereType<RoomPartitionSource>().firstOrNull;

  Future<void> _custom() async {
    final site=_customSource;
    if (site==null) return;
    final result=await Navigator.of(context).push<_AreaLink>(MaterialPageRoute<_AreaLink>(
        builder:(_)=>_CustomAreas(widget.s,site)));
    if (!mounted || result==null) return;
    _switchSaved(true);
    await _open(result);
  }

  Future<void> _remove() async {
    final items = _saved.where((v) => _selected.contains(v.key)).toList();
    if (items.isEmpty) return;
    final confirm = await showDialog<bool>(context:context,builder:(ctx) => AlertDialog(
      title:Text('取消关注所选的 ' + items.length.toString() + ' 个分区？'),
      content:const Text('不会影响已关注的主播。'),
      actions:[
        TextButton(onPressed:() => Navigator.pop(ctx,false),child:const Text('保留')),
        FilledButton(onPressed:() => Navigator.pop(ctx,true),child:const AstraText('取消关注')),
      ],
    ));
    if (!mounted || confirm != true) return;
    try {
      _shelf.change(items,false);
      setState(() {
        _manage=false;
        _selected.clear();
        _readSaved();
      });
    } catch (_) { notice(context,'分区保存失败'); }
  }

  Widget _placeholder(BuildContext context,int i,double ratio) {
    final palette=Theme.of(context).colorScheme;
    final ink=palette.onSurface.withValues(alpha:MediaQuery.highContrastOf(context) ? .24 : .10);
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      AspectRatio(aspectRatio:ratio,child:DecoratedBox(decoration:BoxDecoration(
          color:ink,borderRadius:BorderRadius.circular(12)))),
      const SizedBox(height:9),
      FractionallySizedBox(widthFactor:const [.62,.76,.5][i%3],
        child:DecoratedBox(decoration:BoxDecoration(color:ink,borderRadius:BorderRadius.circular(5)),
          child:const SizedBox(height:9))),
    ]);
  }

  void _jump(bool end) {
    if (_grid.positions.length!=1 || !_grid.position.hasContentDimensions) return;
    final y=end?_grid.position.maxScrollExtent:_grid.position.minScrollExtent;
    if (MediaQuery.disableAnimationsOf(context)) {
      _grid.jumpTo(y);
    } else {
      unawaited(_grid.animateTo(y,duration:const Duration(milliseconds:240),curve:Curves.easeOutCubic));
    }
  }

  Future<void> _pickGroup(Map<String,String> filters) async {
    final key=_favorites?_platform:_group;
    final generation=_generation, saved=_favorites;
    final index=await _systemChoice(context,widget.s.televisionLayout,'筛选分区',filters.values.toList(),
        selected:math.max(0,filters.keys.toList().indexOf(key)));
    if (!mounted || index==null || generation!=_generation || saved!=_favorites) return;
    setState(() {
      if (_favorites) { _platform=filters.keys.elementAt(index); }
      else { _group=filters.keys.elementAt(index);_pages?.select(_group,''); }
      _selected.clear();
    });
  }

  Widget _categories(List<_AreaLink> choices,Map<String,String> filters) {
    final pages=_favorites?null:_pages;
    final tail=pages?.hasNext==true;
    final pending=!_favorites && (_loading || _searching || pages?.pending==true) && choices.isEmpty;
    if (!pending && !_favorites && _error != null && choices.isEmpty) {
      if (_source.id=='tiktok') return _TikDirectoryRecovery(widget.s,_error!,_load);
      final reason=ClientWords.of(context,_error!);
      return Center(child:SingleChildScrollView(
        primary:false,padding:const EdgeInsets.all(16),
        child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:440),
          child:Column(mainAxisSize:MainAxisSize.min,children:[
            Semantics(liveRegion:true,child:Text(reason,textAlign:TextAlign.center)),
            const SizedBox(height:8),
            TextButton.icon(onPressed:_load,icon:const Icon(AstraIcons.refresh),
                label:const AstraText('重试')),
          ])),
      ));
    }
    if (choices.isEmpty && !pending) {
      if (tail) return pages!.tail(context);
      if (_favorites && _keyword.isEmpty && _sites.isNotEmpty) {
        return Center(child:SingleChildScrollView(
          padding:const EdgeInsets.all(16),
          child:Column(mainAxisSize:MainAxisSize.min,children:[
            const AstraText('在分区房间页点关注，即可在这里查看',textAlign:TextAlign.center),
            TextButton.icon(autofocus:widget.s.televisionLayout,icon:const Icon(AstraIcons.area),
              label:const AstraText('全部分区'),onPressed:() {
                final shell=context.findAncestorStateOfType<_ClientState>();
                if (widget.startSaved && shell!=null) {
                  shell.select(2);
                } else {
                  _switchSaved(false);
                }
              }),
          ])));
      }
      return Center(child:Text(ClientWords.of(context,_keyword.isNotEmpty ? '没有匹配的分区' :
        _favorites ? '在分区房间页点关注，即可在这里查看' : '暂时没有分区')));
    }
    final bookmarked = {for (final v in _saved) v.key};
    return LayoutBuilder(builder:(ctx,box) {
      const gap = 9.0;
      final scaler = MediaQuery.textScalerOf(ctx);
      final width = math.max(1.0,box.maxWidth - 24);
      final count = (width / (width < 520 ? 103 : 166)).floor().clamp(1,9);
      final tileWidth = math.max(1.0,(width - gap * (count-1)) / count);
      final compact=!widget.s.televisionLayout && MediaQuery.sizeOf(ctx).shortestSide<600;
      final edge=compact?math.min(tileWidth,72.0):tileWidth/1.63;
      final ratio=tileWidth/edge;
      final pixels=(edge*MediaQuery.devicePixelRatioOf(ctx)).ceil().clamp(48,512);
      final height=edge + 14 + scaler.scale(13)*1.65 + (_favorites ? scaler.scale(11)*1.65 : 0);
      if (pending) {
        final placeholder=Semantics(liveRegion:true,label:ClientWords.of(context,'正在加载分区'),child:ExcludeSemantics(
          child:GridView.builder(primary:false,physics:const NeverScrollableScrollPhysics(),
            padding:const EdgeInsets.fromLTRB(12,8,12,32),
            gridDelegate:SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:count,
              crossAxisSpacing:gap,mainAxisSpacing:gap,mainAxisExtent:height),
            itemCount:count*(box.maxHeight/(height+gap)).ceil(),itemBuilder:(c,i)=>_placeholder(c,i,ratio))));
        return _source.id=='tiktok'?_TikDirectoryPending(widget.s,placeholder,areas:true):placeholder;
      }
      final tiles=GridView.builder(
        controller:_grid,
        key:pages?.scrollKey??PageStorageKey((_favorites,_favorites?_platform:_source.id,_group,_keyword)),
        padding:const EdgeInsets.fromLTRB(12,8,12,32),
        gridDelegate:SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount:count,crossAxisSpacing:gap,mainAxisSpacing:gap,
          mainAxisExtent:height,
        ),
        itemCount:choices.length+(tail?1:0),
        itemBuilder:(_,i) {
          if (i==choices.length) return pages!.tail(context);
          final item = choices[i];
          final image=item.picture??_artwork.lookup(item.address,item.title);
          final sprite=image==null?0:AreaArtwork.sprite(image);
          Widget artwork(Widget fallback)=>ColoredBox(
            color:Theme.of(ctx).colorScheme.surfaceContainerLow,
            child:Center(child:SizedBox.square(dimension:edge,
              child:ClipRRect(borderRadius:BorderRadius.circular(10),
                child:_VisibleCover(widget.s.covers,image,pixels,fallback:fallback,
                  fit:sprite==0?BoxFit.contain:BoxFit.cover,
                  alignment:sprite<0?Alignment.topCenter:sprite>0?Alignment.bottomCenter:Alignment.center)))));
          final VoidCallback? action=_manage?null:()=>unawaited(_toggle(item));
          return _RoomFocus(key:ValueKey(item.key),tv:widget.s.televisionLayout,first:i%count==0,
              details:action,child:GestureDetector(onLongPress:action,onSecondaryTap:action,
              child:Stack(fit:StackFit.expand,children:[
            AreaTile(area:item.tile,index:i,imageRatio:ratio,artwork:image==null?null:artwork,
              showPlatform:_favorites,selecting:_manage,
              selected:_selected.contains(item.key),onTap:() => _open(item)),
            if (_favorites)
              Positioned(left:6,top:6,child:IgnorePointer(child:DecoratedBox(
                decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(7)),
                child:Padding(padding:const EdgeInsets.all(2),child:_SiteBadge(item.site))))),
            if (!_manage && item.address.officialPage!=null)
              Positioned(right:6,top:5,child:IgnorePointer(child:DecoratedBox(
                decoration:BoxDecoration(color:Colors.black54,borderRadius:BorderRadius.circular(6)),
                child:Padding(padding:const EdgeInsets.all(4),child:Icon(Icons.open_in_new,
                  color:Colors.white,size:16,semanticLabel:ClientWords.of(context,'在浏览器中打开')))))),
            if (!_favorites && bookmarked.contains(item.key))
              Positioned(right:item.address.officialPage==null?6.0:34.0,top:5,child:const IgnorePointer(child:Icon(AstraIcons.heartActive,
                  color:Colors.white,size:17,semanticLabel:'已关注'))),
          ])));
        },
      );
      final grid=pages?.watch(tiles)??PageStorage(bucket:_visits.positions,child:tiles);
      final top=widget.s.library.preference('page_show_scroll_top')!=false;
      final bottom=widget.s.library.preference('page_show_goto_button')!=false;
      final rows=((choices.length+(tail?1:0))/count).ceil();
      if ((!top && !bottom) || box.maxHeight<150 || rows*(height+gap)+40-gap<=box.maxHeight) return grid;
      return Column(children:[
        Expanded(child:grid),
        SafeArea(top:false,bottom:false,child:Row(mainAxisAlignment:MainAxisAlignment.end,children:[
          if (filters.length>1 && !_manage && box.maxWidth>=170)
            IconButton(tooltip:'筛选分区',icon:const Icon(Icons.filter_list_rounded),onPressed:()=>_pickGroup(filters)),
          if (top) IconButton(tooltip:'回到顶部',icon:const Icon(Icons.vertical_align_top_rounded),
            onPressed:()=>_jump(false)),
          if (bottom && (box.maxWidth>=100 || !top))
            IconButton(tooltip:'跳到底部',icon:const Icon(Icons.vertical_align_bottom_rounded),
              onPressed:()=>_jump(true)),
        ])),
      ]);
    });
  }

  Widget _platformStrip(Widget controls)=>_SiteStrip(_sites,_source.id,(id) {
    if (!mounted || _favorites || id==_source.id) return;
    final site=_visibleAreas().where((e)=>e.id==id).firstOrNull;
    if (site==null) return;
    widget.s.library.setPreference('areaSource',id);
    _leave();
    _source=site;
    setState(_enter);
  },tv:widget.s.televisionLayout,before:IconButton(tooltip:'关注的分区',onPressed:()=>_switchSaved(true),
    icon:const Icon(AstraIcons.heart)),after:controls);

  bool get canStepBack=>_manage || _keyword.isNotEmpty ||
      _favorites && !widget.startSaved && _sites.isNotEmpty;

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop:!canStepBack,child:_content(context));

  Widget _content(BuildContext context) {
    if (_sites.isEmpty && _saved.isEmpty) {
      return const Center(child:Text('已显示的平台暂无分区，请在平台显示与排序中选择其他平台'));
    }
    // IPTV playlists and selection belong to the guide. Reuse the same
    // browser as Popular with only the surrounding platform bar changed.
    if (!_favorites && _source.id=='iptv') {
      return _Browser(widget.s,widget.open,channelHeader:_platformStrip);
    }
    final groups = <String>{
      for (final a in _items) a.section,
      for (final a in _items) ...?_areaTags[a.code],
    };
    final names = {for (final a in _saved) a.site.id:a.site.title};
    final platforms=<String,String>{
      for(final id in _SiteOrder(widget.s).shown) if (names.containsKey(id)) id:names[id]!,
      ...names,
    };
    final pages=_favorites?null:_pages;
    final filters=_favorites ? {'':'全部',...platforms} :
        pages!=null?(_keyword.isEmpty?{'':'全部',...pages.catalog.tags}:<String,String>{}):
        {if (_keyword.isEmpty) for (final g in groups) g:g};
    final terms=_keyword.toLowerCase().split(RegExp(r'\s+'));
    final shown = pages?.visible()??(_favorites ? _saved : _items).where((v) {
      if (_favorites && _platform.isNotEmpty && _platform != v.site.id) return false;
      final tags=_favorites?null:_areaTags[v.code];
      if (_keyword.isNotEmpty) {
        return v.matches(terms,tags);
      }
      return _favorites || v.section==_group || tags?.contains(_group)==true;
    }).toList();
    if (!_favorites && pages==null && _keyword.isNotEmpty) {
      final known = shown.map((item) => item.key).toSet();
      shown.addAll(_matches.where((v) => known.add(v.key)));
    }
    final controls = Row(mainAxisSize:MainAxisSize.min,children:[
      if (!_manage)
        IconButton(tooltip:'搜索分区',icon:const Icon(AstraIcons.search),onPressed:() async {
          final result = await _TvEditor.of(widget.s).askFor(context,widget.s,'搜索分区','名称或编号',initial:_keyword);
          if (mounted && result != null) await _find(result);
        }),
      if (!_manage && _customSource!=null && (_favorites || _source.id=='douyin'))
        IconButton(tooltip:'补充抖音分区',icon:const Icon(Icons.add),onPressed:_custom),
      if (!_favorites)
        IconButton(tooltip:'刷新分区',icon:const Icon(AstraIcons.refresh),onPressed:_loading ? null : _load),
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
          AstraHomeHeader(child:_platformStrip(controls)),
        if (!_favorites) _mobileNotice(widget.s.library),
        if (_keyword.isNotEmpty)
          Align(alignment:Alignment.centerLeft,child:Padding(padding:const EdgeInsets.symmetric(horizontal:12),
            child:InputChip(label:Text(_keyword,maxLines:1,overflow:TextOverflow.ellipsis),
              onDeleted:() => _find('')))),
        if (_searching || !_favorites && _loading && shown.isNotEmpty)
          const LinearProgressIndicator(minHeight:2),
        if (!_favorites && _error!=null && shown.isNotEmpty)
          ListTile(title:AstraText(_error!,maxLines:2,overflow:TextOverflow.ellipsis),
            trailing:TextButton(onPressed:_load,child:const AstraText('重试'))),
        if (_favorites ? platforms.isNotEmpty : filters.length > 1 && _keyword.isEmpty)
          SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
            for (final e in filters.entries)
              Padding(key:ValueKey((_favorites,_favorites?'':_source.id,e.key)),
                padding:const EdgeInsets.symmetric(horizontal:4), child:ChoiceChip(
                selected:(_favorites ? _platform : _group) == e.key,
                avatar:_favorites && e.key.isNotEmpty
                    ? _SiteBadge(_saved.firstWhere((a)=>a.site.id==e.key).site) : null,
                label:(_favorites?_platform:_group)==e.key
                    ?_SelectedAreaLabel(Text(e.value)):Text(e.value),showCheckmark:false,
                onSelected:(_) => setState(() {
                  if (_favorites) { _platform = e.key; } else { _group = e.key; _pages?.select(_group,''); }
                  _selected.clear();
                }),
              )),
          ])),
        Expanded(child:_categories(shown,filters)),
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

Future<void> _visitArea(BuildContext context,Services services,_AreaLink link,_RoomOpen open,
    {bool Function()? current}) async {
  if (ModalRoute.isCurrentOf(context)==false) return;
  final page=link.address.officialPage;
  if (page!=null) {
    try {
      if (await services.visitArea?.call(link.address)==true) return;
    } catch (_) { /* Fall back to a public address on devices without a browser. */ }
    if (context.mounted && current?.call()!=false && ModalRoute.isCurrentOf(context)!=false) {
      await _publicAddressFallback(context,services,page);
    }
    return;
  }
  final direct=link.target;
  if (direct!=null) {
    await open(direct);
    return;
  }
  await Navigator.of(context).push(MaterialPageRoute<void>(
      settings:const RouteSettings(name:'/area_rooms'),
      builder:(_) => _AreaRooms(services,link,open)));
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
  late _AreaLink link;
  late bool _followed;
  final _browser=GlobalKey<_BrowserState>();

  @override
  void initState() {
    super.initState();
    _readBookmark();
  }

  void _readBookmark() {
    final item=widget.link;
    final saved=_shelf.read().where((e)=>e.key==item.key).firstOrNull;
    link=saved?.enrich(item)??item;
    _followed=saved!=null;
  }

  Future<void> _openRoom(Room room,{Iterable<Room>? origin}) async {
    await widget.open(room,origin:origin);
    if (mounted) setState(_readBookmark);
  }

  Future<void> _change() async {
    await _toggleArea(context,widget.services,link);
    if (mounted) setState(_readBookmark);
  }

  Future<void> _rename() async {
    final value=await _TvEditor.of(widget.services).askFor(context,widget.services,'修改本地分区名',
        '只修改本地显示，保留分区编号和顺序',initial:link.title,limit:60);
    if (!mounted || value==null || !_followed) return;
    try {
      final updated=_shelf.rename(link,value);
      setState(()=>link=updated);
    } catch(e) { notice(context,e is Failure?e.description:'分区改名失败'); }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar:AppBar(title:Text(link.title,maxLines:1,overflow:TextOverflow.ellipsis),
        actions:[
          if (_followed) IconButton(tooltip:'修改本地分区名',onPressed:_rename,icon:const Icon(Icons.edit_outlined)),
          IconButton(tooltip:_followed ? '取消关注分区' : '关注分区',
              onPressed:link.missingSlug && !_followed?null:_change,
              icon:Icon(_followed ? AstraIcons.heartActive : AstraIcons.heart)),
          if (!link.missingSlug) IconButton(tooltip:'刷新',onPressed:() => _browser.currentState?.load(),icon:const Icon(AstraIcons.refresh)),
        ]),
      body:SafeArea(child:link.missingSlug
          ?const Center(child:Padding(padding:EdgeInsets.all(20),child:AstraText('旧分区缺少链接，请重新搜索并关注')))
          :_Browser(widget.services,_openRoom,key:_browser,area:link)),
    );
  }
}
