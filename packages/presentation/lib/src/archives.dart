part of '../astra_presentation.dart';

// A native range calendar is outside the playback remote's focus scope.
// On TV use the same remote-aware choice sheet as the date presets.
Future<DateTime?> _pickTvCalendarDay(BuildContext context,String title,DateTime initial,DateTime first,DateTime last,
    {bool playback=false,bool Function()? current}) async {
  final names=MaterialLocalizations.of(context);
  final seed=initial.isBefore(first)?first:initial.isAfter(last)?last:initial;
  final years=[for(var y=last.year;y>=first.year;y--) y];
  final yi=await _systemChoice(context,true,title,
      [for (final y in years) names.formatYear(DateTime(y))],
      playback:playback,selected:years.indexOf(seed.year));
  if (!context.mounted || yi==null || current?.call()==false) return null;
  final year=years[yi];
  final low=year==first.year?first.month:1,high=year==last.year?last.month:12;
  final mi=await _systemChoice(context,true,title,
      [for (int m=low;m<=high;m++) names.formatMonthYear(DateTime(year,m))],
      playback:playback,selected:seed.month.clamp(low,high)-low);
  if (!context.mounted || mi==null || current?.call()==false) return null;
  final month=low+mi;
  final start=year==first.year && month==first.month?first.day:1;
  final end=year==last.year && month==last.month?last.day:DateUtils.getDaysInMonth(year,month);
  final di=await _systemChoice(context,true,title,
      [for(int d=start;d<=end;d++) names.formatMediumDate(DateTime(year,month,d))],
      playback:playback,selected:seed.day.clamp(start,end)-start);
  if (!context.mounted || di==null || current?.call()==false) return null;
  return DateTime(year,month,start+di);
}


class _Archives extends StatefulWidget {
  const _Archives(this.services, {this.creator,this.playing,this.onCreator,
      this.initialSite,this.initialQuery,this.onPlay});
  final ValueChanged<Room>? onCreator;
  final String? initialSite,initialQuery;
  // A standalone catalogue stays on the stack. A live room instead awaits
  // the selected recording as a route result and owns its current decoder.
  final Future<void> Function(Room)? onPlay;
  final RoomId? playing;
  final Services services;
  final Room? creator;
  @override
  State<_Archives> createState() => _ArchivesState();
}

class _ArchivesState extends State<_Archives> with _PlaybackPanel<_Archives> {
  final _filterFocus=FocusNode(debugLabel:'Replay filter');
  final _creatorFocus=FocusNode(debugLabel:'Replay creator');
  final _creatorInput=TextEditingController();
  final _entryFocus=FocusNode(debugLabel:'Replay result');
  final _pageFocus=FocusNode(debugLabel:'Replay page action');
  final _chooseFocus=FocusNode(debugLabel:'Replay choose creator');
  RoomId? _entry;

  @override
  String get panelTitle=>ClientWords.of(context,'直播回放');

  @override
  List<String> get panelCommands=>[..._panelCommands,if (!_needsCreator && !busy) 'refresh'];

  @override
  int? get panelField=>_filterFocus.hasPrimaryFocus?identityHashCode(_filterFocus):null;

  @override
  bool panelText(int field,String text) {
    if (!panelVisible || panelField!=field || text.length>512 ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(text)) return false;
    _filter(()=>keyword.value=TextEditingValue(text:text,
        selection:TextSelection.collapsed(offset:text.length)));
    return true;
  }

  @override
  Future<bool> panelPress(String action) async {
    if (!panelVisible) return false;
    if (action=='refresh' && !_needsCreator && !busy) {
      unawaited(load(reset:true));
      return true;
    }
    if (action=='ok' && _filterFocus.hasPrimaryFocus) {
      return _focusResults();
    }
    return super.panelPress(action);
  }
  late final api = widget.services.catalog.lookup(
    'replay',
    Capability.replay,
  ) as ReplayDirectory;
  late String site = widget.creator?.id.source ?? (api.sites.contains(widget.initialSite)
      ?widget.initialSite! : api.sites.contains('huya')?'huya':api.sites.firstOrNull??'huya');
  late Room? owner = widget.creator;
  final keyword = TextEditingController();
  ArchiveCatalog? _catalog;
  late _DouyuView _view=site=='douyu' && owner==null && api is DouyuVideos?
      _DouyuView.featured:_DouyuView.creator;
  String _term='',_lastDouyuSearch='';
  String? _initial;
  bool _opening=false;
  bool get _dedicatedHuya=>widget.initialSite=='huya' && site=='huya';
  bool _uploads=false;
  DateTimeRange? dates;
  int? _datePreset;
  bool newest=true,_paused=false,_fillQueued=false,_routeVisible=true;
  // Keep an intentional pause separate from a cancelled in-flight page.
  // Loading one page by hand is never a request to disable infinite scroll.
  bool _automatic=true;
  Timer? _dayBoundary;
  DateTime? _calendarDay;
  Duration? _calendarOffset;

  void _observeCalendar() {
    final front=WidgetsBinding.instance.lifecycleState;
    if (!_routeVisible || dates==null || front!=null && front!=AppLifecycleState.resumed) {
      _dayBoundary?.cancel();
      _dayBoundary=null;
      return;
    }
    final now=DateTime.now();
    final day=DateUtils.dateOnly(now);
    if (_dayBoundary?.isActive==true && _calendarDay==day && _calendarOffset==now.timeZoneOffset) return;
    _dayBoundary?.cancel();
    _calendarDay=day;
    _calendarOffset=now.timeZoneOffset;
    final midnight=DateTime(day.year,day.month,day.day+1);
    _dayBoundary=Timer(midnight.difference(now)+const Duration(seconds:1),(){
      _dayBoundary=null;
      if(mounted && _routeVisible && dates!=null) setState((){});
    });
  }
  int _request=0,_visibleCount=0,_filterRevision=0;
  int? _automaticRequest;
  StreamSubscription<String>? _profile;
  bool _reloadPending=false;
  String? error;
  final scroll=ScrollController();
  late final AppLifecycleListener _lifecycle;
  Timer? _scan;

  bool get more=>_catalog?.more==true;
  bool get busy=>_catalog?.busy==true;
  bool get _firstPageCancelled=>_paused && !busy && _catalog?.awaitingFirstPage==true;
  bool get _filtered=>keyword.text.trim().isNotEmpty || dates!=null;
  bool get _wantsResults=>_filtered && _visibleCount<30;
  bool get _canScan=>!_paused && !busy && more && error==null && _canRead;
  bool get _canRead=>mounted && !_opening && _routeVisible && panelVisible &&
      !const {AppLifecycleState.inactive,AppLifecycleState.paused,AppLifecycleState.detached,AppLifecycleState.hidden}
          .contains(WidgetsBinding.instance.lifecycleState);
  bool get _needsPage=>scroll.hasClients && scroll.position.hasContentDimensions &&
      (scroll.position.extentAfter<500 || _wantsResults || _catalog?.length==0);
  ArchiveFilter get _query=>ArchiveFilter(keyword.text,start:dates?.start,end:dates?.end);

  @override
  void initState() {
    super.initState();
    _filterFocus.addListener(panelChanged);
    _lifecycle=AppLifecycleListener(onStateChange:(state){
      _cancelScan();
      _observeCalendar();
      if (mounted && state==AppLifecycleState.resumed) {
        _gridItems=null;
        setState((){});
      }
      _fill();
    });
    _profile=widget.services.catalog.profileChanges?.listen(_profileChanged);
    scroll.addListener(_fill);
    final initial=widget.initialQuery?.trim()??'';
    if (owner==null && initial.isNotEmpty && widget.initialSite==site &&
        (site=='huya' || site=='douyu' && api is DouyuVideos)) {
      // A direct link must not start a parallel recommendation request.
      _view=_DouyuView.creator;
      _initial=initial;
    } else if (!_needsCreator) {
      unawaited(load());
    }
  }

  // A shelf can belong to a different viewer even for the same creator.
  // Drop its cards and unbind pending dialog results immediately. Refresh
  // only when this panel becomes active, never behind another route.
  void _profileChanged(String platform) {
    if (!mounted || platform!=site || _catalog==null || _local) return;
    _cancelScan();
    ++_request;
    _catalog?.dispose();
    _catalog=null;
    _gridItems=null;
    _gridRows=const [];
    _entry=null;
    error=null;
    panelChanged();
    setState(()=>_reloadPending=true);
  }

  @override
  void dispose() {
    _request++;
    unawaited(_profile?.cancel());
    _filterFocus.removeListener(panelChanged);
    _filterFocus.dispose();
    _creatorFocus.dispose();
    _creatorInput.dispose();
    _entryFocus.dispose();
    _pageFocus.dispose();
    _chooseFocus.dispose();
    _dayBoundary?.cancel();
    _lifecycle.dispose();
    _cancelScan();
    _catalog?.dispose();
    scroll.dispose();
    keyword.dispose();
    super.dispose();
  }

  void _cancelScan() {
    _scan?.cancel();
    _scan=null;
  }

  void _retireRead() {
    ++_request;
    _initial=null;
    _cancelScan();
    _catalog?.cancelPending();
  }

  void _pauseRead() {
    if (!panelVisible || !busy) return;
    _retireRead();
    panelChanged();
    setState(()=>_paused=true);
  }

  // The sheet can stay mounted while a new viewer, creator or collection
  // replaces its contents. A choice from the previous query is then stale.
  bool _currentChoice(int request)=>mounted && request==_request && panelVisible;

  // Measure after layout. A short first page, an empty filtered result or a
  // window resize may leave no scroll event to request the next page.
  void _fill() {
    if (mounted && _initial!=null && _canRead) {
      final job=_request;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final input=_initial;
        if (input==null || !_canRead || job!=_request) return;
        _initial=null;
        if (site=='douyu') {
          unawaited(_submitDouyu(input));
        } else {
          final target=_creatorInputTarget(input);
          if (target!=null) {
            unawaited(_chooseTarget(target));
          } else {
            notice(context,ClientWords.of(context,'房间号、主页链接或 UID 123'));
          }
        }
      });
      WidgetsBinding.instance.ensureVisualUpdate();
      return;
    }
    if (mounted && _reloadPending && _canRead) {
      final job=_request;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_reloadPending && _canRead && job==_request) unawaited(load());
      });
      WidgetsBinding.instance.ensureVisualUpdate();
      return;
    }
    if (!mounted || _fillQueued || _scan!=null || !more || busy || _paused || error!=null) return;
    _fillQueued=true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fillQueued=false;
      if (!_canScan || !_needsPage || _scan!=null) return;
      final ticket=_request;
      _scan=Timer(const Duration(seconds:1),(){
        _scan=null;
        if (ticket==_request && _canScan && _needsPage) unawaited(load(automatic:true));
      });
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _top() {
    if (scroll.hasClients && scroll.position.hasContentDimensions && scroll.offset!=0) {
      scroll.jumpTo(0);
    }
  }

  void _filter(VoidCallback change) {
    _cancelScan();
    setState((){
      ++_filterRevision;
      change();
      _entry=null;
    });
    _top();
    _fill();
  }

  bool _reveal(FocusNode node) {
    final ctx=node.context;
    if (!panelVisible || ctx==null || !ctx.mounted || !node.canRequestFocus) return false;
    node.requestFocus();
    unawaited(Scrollable.ensureVisible(ctx,alignment:.5));
    return true;
  }

  bool _focusResults()=>_reveal(_entryFocus) || _reveal(_pageFocus) ||
      _filterFocus.focusInDirection(TraversalDirection.down);

  // The footer may disappear or move below the viewport on a page load.
  // Follow the first new match, not a row number that sorting can change.
  void _returnToPage(ArchiveCatalog book,int job,int filter,FocusNode? origin) {
    bool stillHere() {
      if (!mounted || job!=_request || filter!=_filterRevision || !panelVisible) return false;
      final current=FocusManager.instance.primaryFocus;
      return current==null || current is FocusScopeNode || current==origin;
    }
    if (!stillHere()) return;
    final rows=book.visible(_query,newest:newest);
    final added=error==null?rows.where(book.addedOnLastPage).firstOrNull:null;
    _entry=added?.id??rows.lastOrNull?.id;
    if (added!=null && added==rows.firstOrNull) _top();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!stillHere()) return;
      if (added!=null && _reveal(_entryFocus)) return;
      if (!_reveal(_pageFocus) && !_reveal(_entryFocus)) _reveal(_chooseFocus);
    });
  }

  Future<void> load({bool reset=false,bool manual=false,bool fromFooter=false,bool automatic=false}) async {
    _reloadPending=false;
    final filter=_filterRevision;
    final focus=widget.services.televisionLayout && (fromFooter || _pageFocus.hasFocus);
    final origin=focus?FocusManager.instance.primaryFocus:null;
    final offset=manual && scroll.hasClients?scroll.offset:null;
    _cancelScan();
    if (reset) {
      panelChanged();
      _request++;
      _initial=null;
      _paused=!_automatic;
      _entry=null;
      error=null;
      if (site!='douyu' && owner!=null && identical(_catalog?.owner,owner)) {
        _catalog!.refresh();
      } else {
        _catalog?.dispose();
        _catalog=null;
      }
      _top();
    }
    ArchiveCatalog? book;
    try {
      book=_catalog??=_buildCatalog();
    } catch (_) {
      setState(()=>error=ClientWords.of(context,'读取本机记录失败，请重试'));
      return;
    }
    if (book==null || _local) {
      setState(()=>error=null);
      return;
    }
    if (manual) book.continueScan();
    if (book.busy || !book.more) return;
    if (manual) _paused=!_automatic;
    final job=++_request;
    _automaticRequest=automatic?job:null;
    final pending=book.next();
    panelChanged();
    setState(()=>error=null);
    try {
      await pending;
    } catch (e) {
      if (mounted && job==_request) {
        error=e is Failure?e.description:'回放列表加载失败，可重试';
      }
    } finally {
      if (mounted && job==_request) {
        // Filtering can reuse this page of results, but not the focus or
        // scroll request issued by the previous search.
        if (focus && filter==_filterRevision) {
          _returnToPage(book,job,filter,origin);
        } else if (filter==_filterRevision && offset!=null && error==null &&
            scroll.hasClients && scroll.offset==offset) {
          // In oldest-first order the next page can precede all visible
          // cards. Bring it into view only if the reader has not moved.
          final first=book.visible(_query,newest:newest).firstOrNull;
          if (first!=null && book.addedOnLastPage(first)) _top();
        }
        setState((){});
        panelChanged();
        _fill();
      }
    }
  }

  Future<void> _selectCollection() async {
    final book=_catalog;
    if (book==null || book.collections.length<2) return;
    final request=_request;
    final groups=book.collections;
    final labels=groups.map((x)=>x.name).toList();
    final seen=<String>{};
    final duplicates=<String>{for (final name in labels) if (!seen.add(name)) name};
    for (final (i,c) in groups.indexed) {
      if (duplicates.contains(c.name)) {
        labels[i]=c.name+' · '+(c.season?'Season ':'Series ')+c.id;
      }
    }
    final index=await _systemChoice(context,widget.services.televisionLayout,
        ClientWords.of(context,'回放合集'),[ClientWords.of(context,'全部合集'),...labels],
        playback:true,selected:book.allCollections?0:groups.indexWhere((x)=>x.key==book.collection?.key)+1);
    if (index==null || !_currentChoice(request) || _catalog!=book || !identical(groups,book.collections)) return;
    final next=index==0?null:groups[index-1];
    if (book.collection?.key==next?.key) return;
    _cancelScan();
    _request++;
    book.select(next);
    _paused=!_automatic;
    _entry=null;
    keyword.clear();
    dates=null;
    _top();
    await load();
  }

  Widget _collectionBar(ArchiveCatalog book) {
    final current=book.collection;
    final title=current==null?ClientWords.of(context,'全部合集'):
        current.name=='指定合集'?ClientWords.of(context,current.name):current.name;
    final canChange=book.collections.length>1;
    final label=ClientWords.of(context,'回放合集');
    return Padding(padding:const EdgeInsets.only(bottom:6),child:Material(
      color:Theme.of(context).colorScheme.surfaceContainerHigh,
      borderRadius:BorderRadius.circular(12),clipBehavior:Clip.antiAlias,
      child:InkWell(onTap:canChange?_selectCollection:null,child:Padding(
        padding:const EdgeInsets.symmetric(horizontal:12,vertical:11),
        child:Row(children:[
          const Icon(Icons.video_library_outlined,size:20),
          const SizedBox(width:9),
          Expanded(child:Text(title,maxLines:2,overflow:TextOverflow.ellipsis,
              semanticsLabel:label+' · '+title,
              style:Theme.of(context).textTheme.titleSmall)),
          if (canChange) const Icon(Icons.expand_more),
        ]),
      ))));
  }

  Widget _scanAction() {
    if (_catalog?.atLimit==true) {
      return TextButton.icon(focusNode:_pageFocus,onPressed:()=>load(reset:true),icon:const Icon(AstraIcons.refresh),
          label:const AstraText('刷新列表'));
    }
    final stalled=_catalog?.canContinue==true;
    if (!more && !stalled) return const SizedBox.shrink();
    return TextButton.icon(key:const ValueKey('replay-next-page'),focusNode:_pageFocus,
        onPressed:busy?null:()=>load(manual:true,fromFooter:true),icon:const Icon(Icons.expand_more),
        label:AstraText(_firstPageCancelled?'重试加载':stalled?'连续三页无新增，继续加载':'加载下一页',
            maxLines:2,overflow:TextOverflow.ellipsis));
  }

  Widget _pendingAction() {
    final ticket=_request;
    return TextButton.icon(key:const ValueKey('replay-cancel-page'),focusNode:_pageFocus,
        onPressed:(){ if (ticket==_request) _pauseRead(); },
        icon:const AstraActivity(size:20),label:const AstraText('取消'));
  }

  Widget _automaticAction()=>TextButton.icon(key:const ValueKey('replay-auto-scan'),
      onPressed:(){
        _automatic=_paused;
        if (!_automatic && busy && _automaticRequest==_request) {
          _pauseRead();
          return;
        }
        _cancelScan();
        setState(()=>_paused=!_automatic);
        if (!_paused) _fill();
      },icon:Icon(_paused?Icons.play_arrow_rounded:Icons.pause_rounded),
      label:AstraText(_paused?'恢复自动查找':'暂停自动查找'));

  void _changeSite(String next) {
    if (site==next) return;
    setState(() {
      site=next;
      owner=null;
      _view=site=='douyu' && api is DouyuVideos?_DouyuView.featured:_DouyuView.creator;
      _term='';
      _lastDouyuSearch='';
      _uploads=false;
      keyword.clear();
      _creatorInput.clear();
      dates=null;
      newest=true;
    });
    unawaited(load(reset:true));
  }

  String stamp(DateTime at) => at.toLocal().toString().split(' ').first;

  List<Room>? _gridItems;
  int _gridWidth=0;
  String _gridUnknown='';
  Duration? _gridOffset;
  List<(String?,List<Room>)> _gridRows=const [];

  // SliverLayoutBuilder also runs on scroll. Keep day grouping tied to
  // the actual catalogue projection and the available column count.
  List<(String?,List<Room>)> _rowsFor(List<Room> items,int columns,String unknown) {
    final offset=DateTime.now().timeZoneOffset;
    if (identical(items,_gridItems) && columns==_gridWidth &&
        unknown==_gridUnknown && offset==_gridOffset) return _gridRows;
    final rows=<(String?,List<Room>)>[];
    String? previous;
    for (final item in items) {
      final at=_catalog?.timestamp(item);
      final date=at==null?unknown:stamp(at);
      if (date!=previous || rows.last.$2.length==columns) {
        rows.add((date==previous?null:date,<Room>[]));
        previous=date;
      }
      rows.last.$2.add(item);
    }
    _gridItems=items;
    _gridWidth=columns;
    _gridUnknown=unknown;
    _gridOffset=offset;
    return _gridRows=rows;
  }
  void _expandPeriod() {
    final range=dates;
    if (range==null) return;
    final start=range.start,end=range.end;
    final earlier=DateTime(start.year,start.month,start.day-7);
    final later=DateTime(end.year,end.month,end.day+7);
    final limit=DateUtils.dateOnly(DateTime.now()),first=DateTime(2000);
    _filter(() {
      _datePreset=null;
      dates=DateTimeRange(start:earlier.isBefore(first)?first:earlier,
          end:later.isAfter(limit)?limit:later);
    });
  }

  Widget _emptyArchives() {
    final term=keyword.text.trim();
    final range=dates;
    final filtered=term.isNotEmpty || range!=null;
    final pending=more || _catalog?.repeated==true;
    final fallback=pending?null:_pageFocus;
    final extend=range!=null && (range.start.isAfter(DateTime(2000)) ||
        range.end.isBefore(DateUtils.dateOnly(DateTime.now())));
    return Column(mainAxisSize:MainAxisSize.min,children:[
      AstraStateMark(filtered?AstraIcons.emptySearch:AstraIcons.offline,size:46),
      const SizedBox(height:10),
      AstraText(_firstPageCancelled?'操作已取消':pending?'已加载的回放中没有匹配项':
          filtered?'没有匹配的回放':
          _local?'本机暂无斗鱼回看记录':site=='douyu' && _view!=_DouyuView.creator?
          '没有匹配的视频':'这位主播暂无公开回放',
          style:Theme.of(context).textTheme.titleMedium,textAlign:TextAlign.center),
      if (filtered) Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Text([
        if (term.isNotEmpty) '「'+term+'」',
        if (range!=null) stamp(range.start)+' – '+stamp(range.end),
      ].join(' · '),textAlign:TextAlign.center,maxLines:3,overflow:TextOverflow.ellipsis)),
      Wrap(spacing:8,alignment:WrapAlignment.center,children:[
        if (pending) _scanAction(),
        if (extend) TextButton(onPressed:_expandPeriod,child:const AstraText('日期范围前后各扩 7 天')),
        if (filtered) TextButton(focusNode:fallback,onPressed:()=>_filter(() { keyword.clear();dates=null; }),
            child:const AstraText('清空筛选'))
        else if (_local) TextButton(focusNode:fallback,onPressed:()=>_openView(_DouyuView.featured),
            child:const AstraText('回放推荐'))
        else TextButton(focusNode:fallback,onPressed:choose,child:const AstraText('更换主播')),
      ]),
    ]);
  }

  List<(String,DateTimeRange?)> _periods(DateTime today) {
    DateTime ago(int n)=>DateTime(today.year,today.month,today.day-n);
    String phrase(String key)=>ClientWords.of(context,key);
    return [
      (phrase('全部日期'),null),
      (phrase('今天'),DateTimeRange(start:today,end:today)),
      (phrase('昨天'),DateTimeRange(start:ago(1),end:ago(1))),
      for (final span in [3,7,30,90,365])
        (ClientWords.of(context,'近 {count} 天',args:{'count':span}),DateTimeRange(start:ago(span-1),end:today)),
      (phrase('今年'),DateTimeRange(start:DateTime(today.year),end:today)),
      (phrase('去年全年'),DateTimeRange(start:DateTime(today.year-1),end:DateTime(today.year,1,0))),
    ];
  }

  // On 1 January "Today" and "This year" have identical bounds. A custom
  // range can also match a preset. Retain the actual choice, but don't label
  // yesterday's fixed range as "Today" when returning after midnight.
  int _selectedPeriod(List<(String,DateTimeRange?)> periods) {
    if (dates==null) return 0;
    final index=_datePreset;
    if (index!=null && index<periods.length && periods[index].$2?.start==dates?.start &&
        periods[index].$2?.end==dates?.end) return index;
    return periods.length;
  }

  String _dateLabel() {
    final range=dates;
    if (range==null) return ClientWords.of(context,'全部日期');
    final periods=_periods(DateUtils.dateOnly(DateTime.now()));
    final selected=_selectedPeriod(periods);
    if (selected<periods.length) return periods[selected].$1;
    final names=MaterialLocalizations.of(context);
    return names.formatShortDate(range.start)+' – '+names.formatShortDate(range.end);
  }

  Future<void> dateFilter() async {
    final today=DateUtils.dateOnly(DateTime.now());
    final first=DateTime(2000);
    final request=_request;
    final periods=_periods(today);
    String phrase(String key)=>ClientWords.of(context,key);
    final choice=await _systemChoice(context,widget.services.televisionLayout,phrase('回放日期范围'),
      [for (final period in periods) period.$1,phrase('自定义起止日期')],playback:true,selected:_selectedPeriod(periods),
      info:phrase('按本地日历筛选已加载的场次，包含起止两天。'));
    if (!mounted || choice==null || !_currentChoice(request)) return;
    final DateTimeRange? range;
    if (choice==periods.length && widget.services.televisionLayout) {
      bool current()=>_currentChoice(request);
      final start=await _pickTvCalendarDay(context,phrase('开始日期'),dates?.start??today,first,today,
          playback:true,current:current);
      if (!mounted || start==null || !current()) return;
      final end=await _pickTvCalendarDay(context,phrase('结束日期'),dates?.end??today,start,today,
          playback:true,current:current);
      if (end==null || !_currentChoice(request)) return;
      range=DateTimeRange(start:start,end:end);
    } else if (choice==periods.length) {
      final saved=dates;
      range=await showDateRangePicker(context:context,firstDate:first,lastDate:today,
        initialDateRange:saved!=null && !saved.end.isAfter(today)?saved:null,
        helpText:phrase('选择回放日期'),saveText:phrase('应用'));
      if (range==null || !_currentChoice(request)) return;
    } else {
      range=periods[choice].$2;
    }
    _filter(() {
      _datePreset=choice<periods.length?choice:null;
      dates=range;
    });
  }

  Future<void> _clearReplayHistory() async {
    final store=widget.services.library;
    if (site!='douyu' || store is! ReplayHistory) return;
    final log=store as ReplayHistory;
    final tv=widget.services.televisionLayout;
    try {
      final snapshot=log is DouyuWatchLog?log.douyuSnapshot():null;
      final rows=snapshot?.counts??log.douyuFootprint();
      if (rows.visits+rows.positions==0) {
        notice(context,ClientWords.of(context,'本机暂无斗鱼回放记录或进度'));
        return;
      }
      final title=ClientWords.of(context,'清空本机斗鱼回放记录与进度');
      final message=[
        ClientWords.of(context,'将清除本机所有主播的 {visits} 条斗鱼回看记录和 {positions} 条播放进度。直播记录、收藏、其他平台和独立观看事件会保留。',
            args:{'visits':rows.visits,'positions':rows.positions}),
        if (widget.playing?.value.startsWith('douyu:')==true)
          ClientWords.of(context,'正在播放的回放会继续保存新进度。'),
      ].join('\n');
      final bool? confirm;
      if (tv) {
        confirm=await _systemChoice(context,true,title,
          [ClientWords.of(context,'取消'),ClientWords.of(context,'清空记录与进度')],info:message)==1;
      } else {
        confirm=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(scrollable:true,
          title:Text(title),content:Text(message),actions:[
            TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx,false),child:const AstraText('取消')),
            FilledButton(style:FilledButton.styleFrom(backgroundColor:Theme.of(ctx).colorScheme.error,
              foregroundColor:Theme.of(ctx).colorScheme.onError),
              onPressed:()=>Navigator.pop(ctx,true),child:const AstraText('清空记录与进度')),
          ]));
      }
      if (!mounted || site!='douyu' || confirm!=true) return;
      if (snapshot!=null && log is DouyuWatchLog) {
        if (!log.clearExpectedDouyu(snapshot.fingerprint)) {
          notice(context,ClientWords.of(context,'记录已变化，请重新确认'));
          return;
        }
      } else {
        if (log.douyuFootprint()!=rows) {
          notice(context,ClientWords.of(context,'记录已变化，请重新确认'));
          return;
        }
        log.clearDouyuReplays();
      }
      if (_local) {
        await load(reset:true);
        if (!mounted) return;
      } else {
        setState((){});
      }
      notice(context,ClientWords.of(context,'已清空本机斗鱼回放记录与进度'));
    } catch (_) {
      if (mounted) notice(context,ClientWords.of(context,'清理未完成，请稍后再试'));
    }
  }

  Future<void> _playArchive(Room item,{bool fromList=false}) async {
    if (_opening || !panelVisible || fromList && _catalog?.contains(item)!=true) return;
    // A playing room may have checkpointed since this card was built.
    final selection=ArchiveStart.read(widget.services.library,item)?.apply(item)??item;
    final play=widget.onPlay;
    if (play==null) {
      final selected=fromList?_creatorFor(item):_ownerOfRecording(item);
      if (selected!=null) widget.onCreator?.call(selected);
      Navigator.pop(context,selection);
      return;
    }
    // Don't let a late sorted page move the selected card under the player.
    // Retain the catalogue itself, including its filters and page cursors.
    _retireRead();
    final job=_request;
    final filter=_filterRevision;
    final restoreFocus=fromList && widget.services.televisionLayout;
    setState(() {
      _opening=true;
      if (restoreFocus) _entry=item.id;
    });
    try {
      await play(selection);
    } catch (failure) {
      if (mounted && _currentChoice(job)) {
        notice(context,ClientWords.of(context,failure is Failure?failure.description:'播放失败'));
      }
    } finally {
      if (mounted) {
        // Rebuilding alone updates progress marks. The watch log also needs
        // new visit times and may now include a previously unseen recording.
        setState(()=>_opening=false);
        if (job==_request && _local) {
          await load(reset:true);
        } else if (restoreFocus && _currentChoice(job) && filter==_filterRevision) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (_currentChoice(job) && filter==_filterRevision && !_opening &&
                _entry==item.id) _reveal(_entryFocus);
          });
        }
        if (mounted) _fill();
      }
    }
  }

  Room? _creatorInputTarget(String raw) {
    final text=SharedText.unwrap(raw);
    if (text==null || text.isEmpty) return null;
    // A compact share can also be syntactically valid as a station name.
    final shared=RoomShare.decode(text);
    if (shared!=null) return shared.id.source==site?shared:null;
    final source=api;
    final creator=source is PagedReplays?source.replayCreator(site,text):null;
    if (creator!=null) return creator;
    final found=widget.services.catalog.identify(text);
    if (found!=null && (found.id.source==site ||
        found.id.source=='replay' && found.id.value.startsWith(site+':'))) return found;
    // A channel/station was checked above. The dedicated Huya entry
    // accepts a numeric room, a presenter UID or an official link.
    if (site=='soop' || site=='chzzk' ||
        _dedicatedHuya && !RegExp(r'^[1-9]\d{0,18}$').hasMatch(text) ||
        site=='jdlive' && !RegExp(r'^[1-9]\d{4,17}$').hasMatch(text) ||
        !RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(text)) return null;
    return Room(RoomId(site,text),name:text,title:'直播回放');
  }

  Future<void> _chooseTarget(Room result) async {
    if (!panelVisible || _opening) return;
    if (result.id.source=='replay') {
      await _playArchive(result);
      return;
    }
    if (result.id.source!=site) return;
    final firstQuery=_needsCreator;
    final uploads=site=='douyu' && (_view==_DouyuView.uploads || _view==_DouyuView.query && _uploads);
    setState(() {
      owner=result;
      _view=uploads?_DouyuView.uploads:_DouyuView.creator;
      _uploads=false;
      _term='';
      if (!firstQuery) {
        keyword.clear();
        dates=null;
        newest=true;
      }
    });
    if (widget.services.televisionLayout) _reveal(_chooseFocus);
    await load(reset:true);
  }

  Future<void> choose() async {
    if (_opening || !panelVisible) return;
    final s = widget.services;
    final platform=site;
    final request=_request;
    final saved=[...s.library.history,...s.library.favorites];
    final live={for (final entry in saved) if (entry.id.source==site) entry.id:entry};
    // A viewer who only watched a recording may have no live-room entry.
    // Keep video authors separate from room numbers. Only Huya's presenter
    // UID can also be compared directly with the UID on a live-room card.
    final authors=<RoomId,Room>{};
    if (site=='douyu' || site=='huya') {
      final known=site=='huya'?live.values.map((entry)=>entry.userId).toSet():const <String>{};
      for (final entry in saved) {
        if (entry.id.source!='replay' || !entry.id.value.startsWith(site+':')) continue;
        final creator=_ownerOfRecording(entry);
        if (creator==null || known.contains(creator.userId)) continue;
        authors.putIfAbsent(creator.id,()=>creator);
      }
    }
    final all=[...live.values,...authors.values];
    final creatorHint=ClientWords.of(context,switch(site) {
      'bilibili'=>'房间号、直播间或合集链接',
      'huya'=>'房间号、主页链接或 UID 123',
      'soop'=>'主播 ID 或主页链接',
      'chzzk'=>'32 位频道 ID 或频道主页',
      'jdlive'=>'京东场次号、直播链接或主播 UID 123',
      _=>'房间号或直播间链接',
    });
    void submit(BuildContext ctx) {
      if (!mounted || !ctx.mounted || ModalRoute.isCurrentOf(ctx)!=true) return;
      if (request!=_request || platform!=site) {
        Navigator.pop(ctx);
        return;
      }
      final target=_creatorInputTarget(_creatorInput.text);
      if (target!=null) {
        Navigator.pop(ctx,target);
      } else {
        notice(ctx,creatorHint);
      }
    }
    _creatorInput.clear();
    final result = await showDialog<Room>(
      context: context,
      builder: (ctx) => _PlaybackChoices(ClientWords.of(ctx,'选择主播'),AlertDialog(
        scrollable:true,
        title: const AstraText('选择主播'),
        content: SizedBox(
          width: 480,
          height: 390,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key:const ValueKey('replay-room-input'),
                focusNode:_creatorFocus,controller:_creatorInput,
                onSubmitted:(_)=>submit(ctx),
                autofocus:widget.services.televisionLayout,
                decoration:InputDecoration(hintText:creatorHint,hintMaxLines:2),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView.builder(itemCount:all.length,itemBuilder:(context,index) {
                  final item=all[index];
                  final label=index<live.length?item.id.value:
                      ClientWords.of(ctx,'主播回放')+' · '+item.userId;
                  void pick()=>Navigator.pop(ctx,item);
                  if (s.televisionLayout) return _TvRow(item.name,pick,value:label);
                  return ListTile(
                    title:Text(item.name,maxLines:1,overflow:TextOverflow.ellipsis),
                    subtitle:Text(label),onTap:pick,
                  );
                }),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const AstraText('取消'),
          ),
          FilledButton(
            onPressed:()=>submit(ctx),
            child: const AstraText('查看回放'),
          ),
        ],
      ),input:_creatorFocus,editor:_creatorInput,onSubmit:()=>submit(ctx)),
    );
    if (result!=null && _currentChoice(request) && platform==site) {
      await _chooseTarget(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.services;
    _routeVisible=ModalRoute.isCurrentOf(context)!=false;
    _observeCalendar();
    final results=_catalog?.visible(_query,newest:newest)??const <Room>[];
    _visibleCount=results.length;
    if (_routeVisible) {
      _fill();
    } else {
      _cancelScan();
    }
    return PopScope<Object?>(
      onPopInvokedWithResult:(done,_) {
        // Invalidate reads at pop, before the reverse animation disposes us.
        if (done) _retireRead();
      },
      child:Scaffold(
      appBar: AppBar(
        title: const AstraText('直播回放'),
        actions: [
          if (site=='douyu' && s.library is ReplayHistory)
            IconButton(tooltip:ClientWords.of(context,'清空本机斗鱼回放记录与进度'),onPressed:_clearReplayHistory,
              icon:const Icon(Icons.delete_outline)),
          IconButton(
            tooltip: ClientWords.of(context,'刷新'),
            onPressed: _needsCreator ? null : () => load(reset: true),
            icon: const Icon(AstraIcons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: CustomScrollView(
            key:const ValueKey('replay-catalog-list'),
            controller: scroll,
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final item in s.catalog.all.where(
                            (e) => api.sites.contains(e.id),
                          ))
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: Text(item.title),
                                showCheckmark: false,
                                selected: item.id == site,
                                autofocus:s.televisionLayout && item.id==site,
                                onSelected: (_) =>_changeSite(item.id),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (site=='douyu' && api is DouyuVideos) _douyuBar(),
                    const SizedBox(height: 8),
                    TextField(
                      key:const ValueKey('replay-keyword'),
                      controller: keyword,focusNode:_filterFocus,
                      textInputAction:TextInputAction.search,
                      onSubmitted:widget.services.televisionLayout?(_)=>_focusResults():null,
                      onChanged: (_) => _filter(() {}),
                      decoration: InputDecoration(
                        prefixIcon: const Icon(AstraIcons.search),
                        hintText:ClientWords.of(context,'搜索标题或主播，空格分词'),
                        isDense: true,
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          tooltip: ClientWords.of(context,'清空关键词'),
                          onPressed: () => _filter(keyword.clear),
                          icon: const Icon(Icons.close),
                        ),
                      ),
                    ),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        TextButton.icon(
                          key:const ValueKey('replay-date-range'),
                          onPressed: dateFilter,
                          icon: const Icon(Icons.date_range_outlined),
                          label: Text(_dateLabel()),
                        ),
                        if (dates != null)
                          IconButton(
                            tooltip: ClientWords.of(context,'清除日期'),
                            onPressed: () => _filter(() => dates = null),
                            icon: const Icon(Icons.clear),
                          ),
                        TextButton.icon(
                          key:const ValueKey('replay-open-query'),focusNode:_chooseFocus,
                          onPressed: choose,
                          icon: const Icon(Icons.person_search_outlined),
                          label: AstraText(owner == null ? '选择主播' : '更换主播'),
                        ),
                        TextButton.icon(
                          key:const ValueKey('replay-sort'),
                          label:AstraText(newest?'最近在前':'最早在前'),
                          onPressed: () => _filter(() => newest = !newest),
                          icon: Icon(newest ? Icons.south : Icons.north),
                        ),
                        if (more && error==null) _automaticAction(),
                      ],
                    ),
                    if (_catalog?.collections.isNotEmpty==true) _collectionBar(_catalog!),
                    if (!_needsCreator)
                      Padding(padding:const EdgeInsets.only(bottom:12),
                        child:Text(ClientWords.of(context,'{name} · 已加载 {count} 条 · 符合 {matches} 条',
                            args:{'name':_heading(),'count':_catalog?.length??0,'matches':results.length}),
                          maxLines:2,overflow:TextOverflow.ellipsis)),
                  ],
                ),
              ),
              SliverLayoutBuilder(
                builder: (ctx, c) {
                  final columns = (c.crossAxisExtent / 195).floor().clamp(
                    c.crossAxisExtent >= 300 ? 2 : 1,
                    6,
                  );
                  final width =
                      (c.crossAxisExtent - (columns - 1) * 12) / columns;
                  Widget card(BuildContext ctx,Room v) {
                      final image = v.cover;
                      final resume=ArchiveStart.read(widget.services.library,v);
                      final part=resume?.page;
                      return InkWell(
                        focusNode:v.id==(_entry??results.firstOrNull?.id)?_entryFocus:null,
                        onTap:()=>_playArchive(v,fromList:true),
                        borderRadius: BorderRadius.circular(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            AspectRatio(
                              aspectRatio: 16 / 9,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    const ColoredBox(
                                      color: Colors.black12,
                                      child: Center(
                                        child: Icon(Icons.play_circle_outline),
                                      ),
                                    ),
                                    if (image != null)
                                      _VisibleCover(widget.services.covers,image,480,
                                          fallback:const SizedBox.shrink()),
                                    if (ArchiveStart.playing(v.id,widget.playing))
                                      Positioned(left:5,top:5,right:5,child:Align(alignment:Alignment.centerLeft,
                                        child:DecoratedBox(decoration:BoxDecoration(
                                          color:Theme.of(ctx).colorScheme.primary,borderRadius:BorderRadius.circular(6)),
                                          child:Padding(padding:const EdgeInsets.symmetric(horizontal:7,vertical:3),
                                            child:AstraText('正在播放',maxLines:1,overflow:TextOverflow.ellipsis,
                                              style:TextStyle(fontSize:12,color:Theme.of(ctx).colorScheme.onPrimary))))))
                                    else if (resume!=null && resume.ms>0)
                                      Positioned(left:5,top:5,right:5,child:Align(alignment:Alignment.centerLeft,
                                        child:DecoratedBox(decoration:BoxDecoration(color:Colors.black54,
                                          borderRadius:BorderRadius.circular(5)),child:Padding(
                                          padding:const EdgeInsets.symmetric(horizontal:5,vertical:3),
                                          child:AstraText(part==null?'上次看到 {time}':'上次看到第 {part} 段 · {time}',
                                            args:{'time':_duration(Duration(milliseconds:resume.ms)),if (part!=null) 'part':part},
                                            maxLines:1,
                                            overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11,color:Colors.white)))))),
                                    if (v.group.isNotEmpty)
                                      Positioned(
                                        left: 6,
                                        right: 6,
                                        bottom: 6,
                                        child: Align(alignment:Alignment.centerRight,
                                          child: ColoredBox(
                                            color: Colors.black54,
                                            child: Padding(
                                              padding: const EdgeInsets.all(3),
                                              child: Text(
                                                v.group,maxLines:1,overflow:TextOverflow.ellipsis,
                                                style: const TextStyle(color:Colors.white,fontSize:11),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              v.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                            _byline(v),
                          ],
                        ),
                      );
                  }
                  final rows=_rowsFor(results,columns,
                      ClientWords.of(context,_local?'已保存进度':'日期未知'));
                  return SliverList.builder(itemCount:rows.length,itemBuilder:(ctx,index) {
                    final (date,items) = rows[index];
                    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                      if (date != null)
                        Padding(padding:const EdgeInsets.fromLTRB(2,10,2,10),
                          child:Text(date,style:Theme.of(ctx).textTheme.titleSmall)),
                      Wrap(spacing:12,runSpacing:10,children:[
                        for (final room in items)
                          SizedBox(key:ValueKey('replay-recording-'+room.id.value),width:width,
                            child:s.televisionLayout?
                                _RoomFocus(tv:true,first:false,child:card(ctx,room)):card(ctx,room)),
                      ]),
                      const SizedBox(height:10),
                    ]);
                  });
                },
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Center(
                    child: _needsCreator
                        ? FilledButton.icon(
                            focusNode:_pageFocus,
                            onPressed: choose,
                            icon: const Icon(Icons.person_search),
                            label: const AstraText('选择主播查看回放'),
                          )
                        : busy
                        ? _pendingAction()
                        : error != null
                        ? Column(mainAxisSize:MainAxisSize.min,children:[
                            if (results.isEmpty) const AstraStateMark(AstraIcons.loadError),
                            TextButton.icon(key:const ValueKey('replay-retry'),focusNode:_pageFocus,
                              onPressed:()=>load(fromFooter:true),icon:const Icon(AstraIcons.refresh),
                              label:Text(ClientWords.of(context,error!)+' · '+ClientWords.of(context,'重试'),textAlign:TextAlign.center)),
                            if (site=='jdlive' && error=='未取得主播的回放标识')
                              TextButton.icon(onPressed:choose,icon:const Icon(Icons.person_search_outlined),
                                label:const AstraText('京东场次号、直播链接或主播 UID 123',
                                  textAlign:TextAlign.center)),
                            if (_catalog?.canDefer==true) TextButton(onPressed:(){
                              _catalog!.defer();
                              unawaited(load(fromFooter:true));
                            },child:const AstraText('先看其他合集')),
                          ])
                        : results.isEmpty
                        ? _emptyArchives()
                        : more || _catalog?.repeated==true
                        ? _scanAction()
                        : const AstraText('已到末尾'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ));
  }
}
