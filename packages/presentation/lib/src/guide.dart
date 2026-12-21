part of '../astra_presentation.dart';

class _ProgrammeList extends StatefulWidget {
  const _ProgrammeList(this.guide,this.channel,this.selectProgramme,{super.key,this.directFocus=false,this.standalone=false});
  final bool directFocus,standalone;
  final ValueChanged<Programme?> selectProgramme;
  final Guide guide;
  final Room channel;
  @override
  State<_ProgrammeList> createState() => _ProgrammeListState();
}

class _ProgrammeListState extends State<_ProgrammeList> {
  late ChannelSchedule _schedule;
  List<Programme> get entries=>_schedule.entries;
  ChannelSchedule _localSchedule() {
    final guide=widget.guide;
    if (guide is GuideSchedules) return (guide as GuideSchedules).scheduleFor(widget.channel);
    return (channel:widget.channel,entries:guide.programmes(widget.channel));
  }
  bool loading = false, earlier = false;
  DateTime? selectedDate;
  Timer? tick;
  StreamSubscription<RoomId?>? updates;
  int _generation=0;
  DateTime? _requested;
  String? _failure;
  GuideAvailability _access=(automatic:true,refresh:true,hint:null);
  GuideAvailability _availability() {
    final guide=widget.guide;
    return guide is GuideRefreshPolicy?(guide as GuideRefreshPolicy).availabilityFor(widget.channel):
        (automatic:true,refresh:true,hint:null);
  }

  @override
  void initState() {
    super.initState();
    _attach();
  }

  final _list=ScrollController(keepScrollOffset:false);
  final _dateChoice=GlobalKey();
  final _anchor=FocusNode(debugLabel:'Current TV programme');
  bool _position=true;
  int _revision=0;

  DateTime _day(DateTime at) {
    final local=at.toLocal();
    return DateTime(local.year,local.month,local.day);
  }
  bool _playing(Programme row)=>row.sameSlot(widget.channel.timeshift);

  void _tick() {
    tick?.cancel();
    if (!mounted) return;
    final now=DateTime.now();
    var next=DateTime(now.year,now.month,now.day,now.hour,now.minute+1);
    for (final programme in entries) {
      if (programme.start.isAfter(now) && programme.start.isBefore(next)) next=programme.start;
      if (programme.end.isAfter(now) && programme.end.isBefore(next)) next=programme.end;
    }
    tick=Timer(next.difference(now)+const Duration(milliseconds:40),(){
      if (!mounted) return;
      if (TickerMode.valuesOf(context).enabled) {
        if (!loading && _stale(entries) && (_requested==null ||
            DateTime.now().difference(_requested!)>=const Duration(minutes:15))) {
          unawaited(_read());
        } else {
          setState((){});
        }
      }
      _tick();
    });
  }

  void _replace(ChannelSchedule value) {
    if (entries.isEmpty && value.entries.isNotEmpty) _position=true;
    _schedule=value;
    _revision++;
    if (selectedDate!=null && !_hasDay(selectedDate!)) {
      selectedDate=null;
      _position=true;
    }
    _tick();
  }

  bool _hasDay(DateTime at)=>at==_day(DateTime.now()) || entries.any((row)=>_day(row.start)==at);
  void _filter(DateTime? day,{bool? includePast}) {
    setState((){
      selectedDate=day;
      if (includePast!=null) earlier=includePast;
      _position=true;
      _revision++;
    });
  }

  void _positionList(double offset,bool focus) {
    final ticket=_generation,rev=_revision;
    _position=false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ticket!=_generation || rev!=_revision) return;
      final chip=_dateChoice.currentContext;
      if (chip!=null && chip.mounted) unawaited(Scrollable.ensureVisible(chip,alignment:.5));
      if (!_list.hasClients) return;
      final scroll=_list.position;
      _list.jumpTo(offset.clamp(0.0,scroll.maxScrollExtent).toDouble());
      if (!focus) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || ticket!=_generation || rev!=_revision || ModalRoute.isCurrentOf(context)!=true) return;
        if (_anchor.context!=null && _anchor.canRequestFocus && FocusManager.instance.primaryFocus is FocusScopeNode) {
          _anchor.requestFocus();
        }
      });
    });
  }

  bool _stale(List<Programme> schedule) {
    final now=DateTime.now();
    return !schedule.any((row)=>row.end.isAfter(now));
  }

  void _attach() {
    final guide=widget.guide;
    final ticket=++_generation;
    Object? source()=>guide is GuideSelection?(guide as GuideSelection).selectionFor(widget.channel):null;
    final selection=source();
    unawaited(updates?.cancel());
    if (guide is GuideEvents) {
      updates=(guide as GuideEvents).guideChanges.listen((id){
        if (!mounted || ticket!=_generation || id!=null && id!=widget.channel.id) return;
        try {
          // A changed source may have no cached rows yet. Retire the
          // previous request and run the new source's own refresh policy.
          if (selection!=source()) {
            _attach();
            return;
          }
          final rows=_localSchedule();
          setState((){
            _replace(rows);
            _access=_availability();
            _failure=null;
            if (id!=null) selectedDate=null;
          });
        } catch (_) {setState(()=>_failure='节目单读取失败');}
      });
    }
    loading=false;
    selectedDate=null;
    earlier=widget.channel.timeshift!=null;
    _position=true;
    _schedule=(channel:widget.channel,entries:const <Programme>[]);
    _revision++;
    _tick();
    _requested=null;
    _failure=null;
    unawaited(_read());
  }

  // A parent may replace the channel without publishing a guide event.
  // The archive policy can change even if the display name stays the same.
  static Object _stationKey(Room room)=>(
    room.id,room.playlist,room.programmeId,room.name,room.station.alias,room.link,
    room.station.mode,room.station.template,room.station.days,room.station.correction,
  );

  @override
  void didUpdateWidget(_ProgrammeList old) {
    super.didUpdateWidget(old);
    if (!identical(old.guide,widget.guide) || _stationKey(old.channel)!=_stationKey(widget.channel)) {
      _attach();
    } else if (!old.channel.sameChannelSelection(widget.channel)) {
      selectedDate=null;
      earlier=widget.channel.timeshift!=null;
      _position=true;
      _revision++;
    }
  }

  @override
  void dispose() {
    _generation++;
    unawaited(updates?.cancel());
    tick?.cancel();
    _list.dispose();
    _anchor.dispose();
    super.dispose();
  }

  Future<void> _read({bool force=false}) async {
    if (loading) return;
    final guide=widget.guide,room=widget.channel,ticket=_generation;
    try {
      final cached=_localSchedule();
      final policy=_availability();
      setState((){
        _replace(cached);
        _failure=null;
        _access=policy;
        loading=force?policy.refresh:policy.automatic && _stale(cached.entries);
        if (!loading && !policy.automatic) _requested=DateTime.now();
      });
      if (!loading) return;
      _requested=DateTime.now();
      if (guide is ScopedGuide) {
        await (guide as ScopedGuide).refreshFor(room);
      } else {
        await guide.reload(channels:false);
      }
      if (!mounted || ticket!=_generation) return;
      final rows=_localSchedule();
      setState((){
        _replace(rows);
        _access=_availability();
        if (guide.error!=null && (force || rows.entries.isEmpty)) _failure=guide.error;
      });
    } catch (_) {
      if (mounted && ticket==_generation) setState(()=>_failure='节目单更新失败，原数据已保留');
    } finally {
      if (mounted && ticket==_generation && loading) setState(()=>loading=false);
    }
  }

  Widget _emptyGuide() {
    final problem=_failure;
    final unmatched=entries.isEmpty;
    return Center(child:SingleChildScrollView(primary:false,padding:const EdgeInsets.all(16),
      child:Column(mainAxisSize:MainAxisSize.min,children:[
        if (!loading) AstraStateMark(problem!=null?AstraIcons.loadError:AstraIcons.emptySearch,size:42),
        const SizedBox(height:8),
        Text(_schedule.channel.name,maxLines:1,overflow:TextOverflow.ellipsis,
            style:Theme.of(context).textTheme.titleSmall),
        const SizedBox(height:5),
        AstraText(loading?'正在读取节目单':problem??(unmatched?_access.hint:null)??(unmatched?'暂未匹配此频道，可手动选择对应电视台。':
            selectedDate!=null?'所选日期没有节目。':'暂无后续节目，可查看已播记录。'),
            textAlign:TextAlign.center),
        if (!loading) Wrap(alignment:WrapAlignment.center,spacing:8,children:[
          if (unmatched) TextButton.icon(onPressed:select,icon:const Icon(Icons.link),
            label:const AstraText('手动匹配'))
          else TextButton(onPressed:()=>_filter(null,includePast:true),
            child:const AstraText('查看全部节目')),
          if (_access.refresh && (unmatched || problem!=null)) TextButton.icon(onPressed:()=>_read(force:true),
            icon:const Icon(AstraIcons.refresh),label:const AstraText('更新节目单')),
        ]),
      ])));
  }

  Future<void> select() async {
    final service = widget.guide;
    final ticket=_generation;
    final all = service is ScopedGuide ? (service as ScopedGuide).namesFor(widget.channel) : service.guideIds;
    var term = '';
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, redraw) {
          final query=term.toLowerCase();
          final ids=query.isEmpty?all:all.where((v)=>v.toLowerCase().contains(query)).toList();
          void choose(String name) {
            if (ModalRoute.of(ctx)?.isCurrent==true) Navigator.pop(ctx,name);
          }
          // A single scrolling region keeps the automatic choice and the
          // search input reachable with a landscape keyboard or large type.
          return AlertDialog(
            title:const AstraText('匹配节目单频道',maxLines:2,overflow:TextOverflow.ellipsis),
            insetPadding:const EdgeInsets.symmetric(horizontal:16,vertical:12),
            content:SizedBox(width:460,height:440,child:ListView.builder(
              primary:false,
              itemCount:ids.isEmpty?3:ids.length+2,
              itemBuilder:(context,i) {
                if (i==0) return TextFormField(
                  key:const ValueKey('guide-station-query'),initialValue:term,
                  decoration:InputDecoration(hintText:ClientWords.of(ctx,'查找电视台')),
                  onChanged:(v)=>redraw(()=>term=v.trim()),
                  onFieldSubmitted:(_){
                    if (term.isNotEmpty && ids.length==1) choose(ids.single);
                  },
                );
                if (i==1) return ListTile(autofocus:widget.directFocus,
                    title:const AstraText('自动匹配'),onTap:()=>choose(''));
                if (ids.isEmpty) return Padding(padding:const EdgeInsets.all(12),
                  child:AstraText(term.isEmpty?'暂无可选电视台，请先在 IPTV 设置中添加节目单。':
                    '没有匹配的电视台，请更换关键词。',textAlign:TextAlign.center));
                final name=ids[i-2];
                return ListTile(title:Text(name),onTap:()=>choose(name));
              },
            )),
          );
        },
      ),
    );
    if (result != null && mounted && ticket==_generation) {
      final available=service is ScopedGuide?(service as ScopedGuide).namesFor(widget.channel):service.guideIds;
      if (result.isNotEmpty && !available.contains(result)) {
        notice(context,ClientWords.of(context,'节目单已更新，请重新选择'));
        return;
      }
      try {
        widget.guide.map(widget.channel,result.isEmpty?null:result);
        _filter(null,includePast:widget.channel.timeshift!=null);
        await _read();
      } catch (_) {
        if (mounted) notice(context,ClientWords.of(context,'节目单读取失败'));
      }
    }
  }

  Future<void> _details(Programme entry) async {
    final ticket=_generation,channel=_schedule.channel,original=widget.channel;
    final playing=original.timeshift;
    final now=DateTime.now();
    final live=entry.contains(now),upcoming=entry.start.isAfter(now),here=_playing(entry);
    final reason=live || upcoming || here?null:channel.station.unavailable(entry,now,live:channel.link);
    final canPlay=!upcoming && !here && reason==null &&
        (!live || playing!=null || widget.standalone);
    final confirmed=await showDialog<bool>(context:context,builder:(ctx) {
      final dates=MaterialLocalizations.of(ctx);
      final start=dates.formatMediumDate(entry.start.toLocal())+' '+time(entry.start);
      final end=(_day(entry.start)==_day(entry.end)?'':dates.formatMediumDate(entry.end.toLocal())+' ')+time(entry.end);
      return AlertDialog(scrollable:true,title:Text(entry.name),
        content:Text([
          start+' – '+end,
          if (upcoming) ClientWords.of(ctx,'节目尚未开始')
          else if (here) ClientWords.of(ctx,'回看中')
          else if (live) ClientWords.of(ctx,'直播中')
          else if (reason!=null) ClientWords.of(ctx,reason)
          else if (channel.station.implicitReplay) ClientWords.of(ctx,'此频道未声明回看规则，将尝试按节目时间播放。'),
          if (entry.detail.isNotEmpty) entry.detail,
        ].join('\n\n')),
        actions:[
          TextButton(autofocus:!canPlay,onPressed:()=>Navigator.pop(ctx),child:const AstraText('关闭')),
          if (canPlay) FilledButton(autofocus:true,onPressed:()=>Navigator.pop(ctx,true),
              child:AstraText(live?(widget.standalone?'播放频道':'返回直播'):channel.station.implicitReplay?'尝试回看':'播放回看')),
        ]);
    });
    if (!mounted || confirmed!=true || ticket!=_generation ||
        !widget.channel.sameChannelSelection(original)) return;
    // The guide can refresh, arrive late or cross a programme boundary while
    // the user is reading the synopsis. Never play a replacement by row index.
    // A different window may commit a new schedule without a local event.
    final ChannelSchedule latest;
    try {
      latest=_localSchedule();
    } catch (_) {
      notice(context,ClientWords.of(context,'节目单读取失败'));
      return;
    }
    setState(()=>_replace(latest));
    final matches=latest.entries.where((row)=>entry.sameSlot(row) &&
        row.name==entry.name && row.catchupId==entry.catchupId).take(2).toList();
    final at=DateTime.now();
    if (matches.length!=1 || entry.contains(at)!=live) {
      notice(context,ClientWords.of(context,'节目单已更新，请重新选择'));
      return;
    }
    if (!live) {
      final link=latest.channel.link;
      if (link==null) return;
      try {
        final station=latest.channel.station;
        final reason=station.unavailable(matches.single,at,live:link);
        if (reason!=null) {
          notice(context,ClientWords.of(context,reason));
          return;
        }
        station.playback(link,matches.single,at);
      } catch (_) {
        notice(context,ClientWords.of(context,'频道回看地址无效'));
        return;
      }
    }
    widget.selectProgramme(live?null:matches.single);
  }

  String two(int n) => n.toString().padLeft(2, '0');
  String time(DateTime at) => two(at.toLocal().hour) + ':' + two(at.toLocal().minute);
  @override
  Widget build(BuildContext context) {
    final now=DateTime.now();
    final today=_day(now);
    final selected=selectedDate;
    final replay=widget.channel.timeshift;
    final station=_schedule.channel.station;
    final colors=Theme.of(context).colorScheme;
    final scale=MediaQuery.textScalerOf(context);
    final locale=MaterialLocalizations.of(context);
    String text(String key)=>ClientWords.of(context,key);
    String label(DateTime d) {
      if (d==today) return text('今天');
      if (d==DateTime(today.year,today.month,today.day-1)) return text('昨天');
      if (d==DateTime(today.year,today.month,today.day+1)) return text('明天');
      return locale.formatShortMonthDay(d);
    }
    final dates=<DateTime>{today};
    final rows=<({DateTime day,Programme? item})>[];
    final rowHeight=math.max(62.0,scale.scale(15)*1.48+scale.scale(12)*1.55+17);
    final dayHeight=math.max(36.0,scale.scale(13)*1.6+12);
    DateTime? last;
    int focusIndex=-1,activeIndex=-1;
    for (final entry in entries) {
      final date=_day(entry.start);
      dates.add(date);
      if (selected==null? !earlier && !entry.end.isAfter(now):
          date!=selected && !(selected==today && entry.contains(now))) continue;
      if (last!=date) {
        rows.add((day:date,item:null));
        last=date;
      }
      if (_playing(entry)) focusIndex=rows.length;
      if (activeIndex<0 && entry.end.isAfter(now)) activeIndex=rows.length;
      rows.add((day:date,item:entry));
    }
    if (focusIndex<0) focusIndex=activeIndex<0?1:activeIndex;
    double height(int i)=>rows[i].item==null?dayHeight:rowHeight;
    if (_position && rows.isNotEmpty) {
      double offset=0;
      for (int i=0;i<math.max(0,focusIndex-2);i++) {offset+=height(i);}
      _positionList(offset,widget.directFocus);
    }
    final days=dates.toList()..sort();
    final header=Row(children:[
      const SizedBox(width:12),
      Expanded(child:AstraText(replay==null?'节目单':'回看中',maxLines:1,overflow:TextOverflow.ellipsis,
          style:const TextStyle(fontWeight:FontWeight.w600,fontSize:17))),
      IconButton(autofocus:widget.directFocus && rows.isEmpty,
          tooltip:text(earlier?'从当前开始':'包括已播'),
          onPressed:()=>_filter(null,includePast:!earlier),
          icon:Icon(earlier?Icons.schedule:AstraIcons.recent)),
      IconButton(tooltip:text('手动匹配'),onPressed:loading?null:select,icon:const Icon(Icons.link)),
      IconButton(tooltip:text(_access.refresh?'更新节目单':_access.hint??'本地节目单需重新导入'),
          onPressed:loading || !_access.refresh?null:()=>_read(force:true),icon:const Icon(AstraIcons.refresh)),
    ]);
    final top=Column(mainAxisSize:MainAxisSize.min,children:[
      header,
      if (replay!=null)
        Padding(padding:const EdgeInsetsDirectional.only(start:12,end:8),child:Row(children:[
          Expanded(child:Text(replay.name,maxLines:1,overflow:TextOverflow.ellipsis)),
          TextButton(onPressed:()=>widget.selectProgramme(null),child:const AstraText('返回直播')),
        ])),
      if (entries.isNotEmpty)
        SingleChildScrollView(scrollDirection:Axis.horizontal,primary:false,
          padding:const EdgeInsets.symmetric(horizontal:12),
          child:Row(children:[
            ChoiceChip(key:selected==null?_dateChoice:null,label:AstraText(earlier?'全部':'当前及以后'),
              selected:selected==null,onSelected:(_)=>_filter(null)),
            for (final d in days) Padding(padding:const EdgeInsetsDirectional.only(start:6),
              child:ChoiceChip(key:selected==d?_dateChoice:null,label:Text(label(d)),
                selected:selected==d,onSelected:(v)=>_filter(v?d:null))),
          ])),
      if (loading) const LinearProgressIndicator()
      else if (rows.isNotEmpty && _failure!=null)
        Padding(padding:const EdgeInsets.all(8),child:Semantics(liveRegion:true,child:
          AstraText(_failure!,style:TextStyle(color:colors.error)))),
    ]);
    return Material(child:LayoutBuilder(builder:(ctx,box) {
      // Keep the list navigable on a short landscape panel or when the
      // keyboard opens. The header scrolls separately only when necessary.
      final cap=math.max(0.0,box.maxHeight-math.min(rowHeight,box.maxHeight*.5));
      return Column(children:[
        ConstrainedBox(constraints:BoxConstraints(maxHeight:cap),
          child:SingleChildScrollView(primary:false,child:top)),
        Expanded(child:rows.isEmpty?_emptyGuide():ListView.builder(
          controller:_list,primary:false,padding:EdgeInsets.zero,itemCount:rows.length,
          itemExtentBuilder:(i,_)=>i<rows.length?height(i):null,
          itemBuilder:(ctx,i) {
            final row=rows[i],info=row.item;
            if (info==null) {
              return ColoredBox(color:colors.surfaceContainerHigh,child:Padding(
                padding:const EdgeInsets.symmetric(horizontal:14),
                child:Align(alignment:AlignmentDirectional.centerStart,child:Semantics(header:true,
                  child:Text(locale.formatMediumDate(row.day),maxLines:1,overflow:TextOverflow.ellipsis,
                    style:TextStyle(fontSize:13,color:colors.onSurfaceVariant,fontWeight:FontWeight.w600))))));
            }
            final active=info.contains(now),playing=_playing(info),past=!info.end.isAfter(now);
            final available=past && station.unavailable(info,now,live:_schedule.channel.link)==null;
            final status=playing?'回看中':active?'直播中':available?
                (station.implicitReplay?'尝试回看':'可回看'):null;
            final accent=playing || active && replay==null;
            final ink=accent?colors.primary:past && !available?colors.onSurfaceVariant:colors.onSurface;
            final range=time(info.start)+' – '+
                (_day(info.end)==row.day?'':label(_day(info.end))+' ')+time(info.end);
            final body=InkWell(
              focusNode:i==focusIndex?_anchor:null,
              onTap:()=>_details(info),
              child:Padding(padding:const EdgeInsets.symmetric(horizontal:14),
                child:Column(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.start,
                  children:[
                    Text(info.name,maxLines:1,overflow:TextOverflow.ellipsis,
                        style:TextStyle(color:ink,fontWeight:accent?FontWeight.w600:FontWeight.w400,fontSize:15)),
                    const SizedBox(height:3),
                    Row(children:[
                      Flexible(child:Text(range,maxLines:1,overflow:TextOverflow.ellipsis,
                          style:TextStyle(color:colors.onSurfaceVariant,fontSize:12))),
                      if (status!=null) ...[
                        const SizedBox(width:8),
                        // A short status should not reserve half the line at large text sizes.
                        ConstrainedBox(
                          constraints:BoxConstraints(maxWidth:math.max(0.0,(box.maxWidth-36)/2)),
                          child:AstraText(status,maxLines:1,overflow:TextOverflow.ellipsis,
                            style:TextStyle(color:colors.primary,fontSize:12,fontWeight:FontWeight.w600))),
                      ],
                    ]),
                  ])));
            return Material(color:accent?colors.primaryContainer.withValues(alpha:.38):colors.surface,
              child:Semantics(selected:accent,child:widget.directFocus?
                _RoomFocus(tv:true,first:false,child:body):body));
          },
        )),
      ]);
    }));
  }
}
