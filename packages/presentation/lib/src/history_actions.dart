part of '../astra_presentation.dart';

extension _JournalTools on _WatchHistoryState {
  Room? _linkedRoom(WatchObservation event) {
    final room=_links[event.roomHash];
    return room!=null && event.refersTo(room.id)?room:null;
  }

  String _eventSite(WatchObservation event,Room? room) {
    final site=event.platform=='replay' && room!=null?WatchObservation.origin(room.id):event.platform;
    if (site==null || site=='replay') return ClientWords.of(context,'视频');
    return _names[site]??site;
  }

  Map<String,Room> _findRooms(RoomJournalKeys store) {
    if (_events.isEmpty) return const {};
    final keys={for (final item in _events) item.roomHash};
    final out=<String,Room>{};
    final db=library;
    final follows=db is JournalFollows?(db as JournalFollows).followsForEvents(keys):db.favorites;
    for (final room in follows.followedBy(_recent.map((e)=>e.room))) {
      if (const {'file','direct','iptv'}.contains(room.id.source) || WatchObservation.origin(room.id)==null) continue;
      final key=store.observationKey(room.id);
      if (!keys.contains(key)) continue;
      final previous=out[key];
      if (previous==null || room.publicHandle.isNotEmpty || previous.publicHandle.isEmpty) out[key]=room;
    }
    return out;
  }

  Future<bool> _deleteVisits(Set<String> keys) async {
    final store=library;
    if (store is! JournalEditing || keys.isEmpty) return false;
    final selected=_recent.where((v)=>keys.contains(v.room.id.key)).toList();
    if (selected.length!=keys.length) { _reload();return false; }
    if (!await _confirm('移除所选 '+selected.length.toString()+' 条观看历史？'
        '相应的访问次数也会移除，关注和本地观看事件保留。','移除所选') || !mounted) return false;
    try {
      (store as JournalEditing).removeVisits(selected);
      _reload();
      notice(context,'已移除 '+selected.length.toString()+' 条观看历史');
      return true;
    } catch (_) {
      _reload();
      notice(context,'记录已变化或写入失败，已刷新列表，请重新选择');
      return false;
    }
  }

  Future<bool> _deleteEvents(List<int> indices) async {
    final store=library;
    if (store is! JournalEditing || indices.isEmpty ||
        indices.any((i)=>i<0 || i>=_events.length)) return false;
    final selected=[for (final i in indices) _events[i]];
    if (!await _confirm('删除选中的 '+selected.length.toString()+' 条本地事件？'
        '对应的观看历史会保留。缺少开始或停止事件的时段不再计入观看时长。','删除所选') || !mounted) return false;
    try {
      (store as JournalEditing).removeEvents(selected);
      _reload();
      notice(context,'已删除 '+selected.length.toString()+' 条本地事件');
      return true;
    } catch (_) {
      _reload();
      notice(context,'事件列表已变化或写入失败，请重新选择');
      return false;
    }
  }

  Future<DateTimeRange?> _journalDates(DateTimeRange? previous) async {
    final today=DateUtils.dateOnly(DateTime.now());
    final first=DateTime(today.year,today.month,today.day-366);
    DateTime bound(DateTime day)=>day.isBefore(first)?first:day.isAfter(today)?today:day;
    final initial=previous==null?null:DateTimeRange(start:bound(previous.start),end:bound(previous.end));
    if (!widget.s.televisionLayout) {
      return showDateRangePicker(context:context,firstDate:first,lastDate:today,
          initialDateRange:initial,helpText:ClientWords.of(context,'本地观看记录'));
    }
    final start=await _pickTvCalendarDay(context,ClientWords.of(context,'开始日期'),
        initial?.start??today,first,today);
    if (!mounted || start==null) return null;
    final end=await _pickTvCalendarDay(context,ClientWords.of(context,'结束日期'),
        initial?.end??today,start,today);
    return mounted && end!=null?DateTimeRange(start:start,end:end):null;
  }

  Future<void> _inspectEvent(int index,VoidCallback filterRoom) async {
    if (index<0 || index>=_events.length) return;
    final entry=_events[index],room=_linkedRoom(entry);
    final video=room?.id.source=='replay' || entry.platform=='replay' ||
        const {'instagram','kwai'}.contains(entry.platform);
    final time=entry.at.toLocal().toString().split('.').first;
    final reason=_journalLabels(context)[entry.reason];
    final following=!video && room!=null && library.follows(room.id);
    final answer=await showDialog<int>(context:context,builder:(ctx)=>AlertDialog(
      scrollable:true,title:Text(entry.stopped?'本地停止观看':'本地开始观看'),
      content:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
        Text(time),
        Text(_eventSite(entry,room)),
        if (entry.label.isNotEmpty) Text(entry.label),
        if (reason!=null) Text(reason),
        const SizedBox(height:12),
        if (room==null && !video) const Text('本机未找到可关联的房间，保留原始事件。'),
        if (room!=null) ...[
          if (room.title.isNotEmpty) Text('本机最近保存的标题 · '+room.title),
          if (!video) SelectableText('房间号 · '+room.id.value),
          if (room.id.source=='douyin' && room.publicHandle.isNotEmpty)
            SelectableText('抖音号 · '+room.publicHandle),
        ],
        const SizedBox(height:8),
        if (!video) const Text('时间来自本机观看记录，主播实际开播和关播时间以平台为准。'),
      ]),actions:[
        TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx),child:const AstraText('关闭')),
        if (widget.journalRoom==null)
          TextButton(onPressed:()=>Navigator.pop(ctx,3),child:AstraText(video?'仅看此视频':'仅看此房间')),
        if (!video && widget.journalRoom==null && room!=null && _canReadRoomJournal(library,room))
          TextButton(onPressed:()=>Navigator.pop(ctx,4),child:const AstraText('本房间观看日志')),
        if (!video && room!=null && !following)
          TextButton(onPressed:()=>Navigator.pop(ctx,1),child:const AstraText('关注')),
        if (room!=null && widget.journalRoom==null)
          FilledButton(onPressed:()=>Navigator.pop(ctx,2),child:video?const AstraText('继续观看'):const Text('重新打开房间')),
      ]));
    if (!mounted || answer==null) return;
    if (answer==3) { filterRoom();return; }
    if (room==null) return;
    if (answer==4) {
      await _roomJournal(context,widget.s,room);
    } else if (answer==1) {
      await _setFollowing(context,widget.s,room,true);
    } else {
      await widget.open(room);
    }
    if (mounted) _reload();
  }

  Future<void> _saveEvents(List<int> indices) async {
    if (_savingEvents) { notice(context,ClientWords.of(context,'正在导出其他文件'));return; }
    if (indices.isEmpty || indices.any((i)=>i<0 || i>=_events.length)) {
      notice(context,ClientWords.of(context,'此范围暂无本地记录'));
      return;
    }
    final archive=library,save=widget.s.saveJournalText,report=widget.s.saveJournalReport;
    final selected=[for (final i in indices) _events[i]];
    final revision=_revision,links=_links;
    final custom=archive is JournalEditing && save!=null;
    final projector=archive is JournalDocuments?archive as JournalDocuments:null;
    // exportJournal() below is a whole-library fallback, even when
    // every index in a smaller scoped snapshot has been selected.
    if (!custom && (widget.journalRoom!=null || indices.length!=_events.length)) {
      notice(context,'当前设备仅支持从记录选项导出全部脱敏事件');
      return;
    }
    final include=<String>{};
    final canChoose=custom && projector!=null && report!=null;
    var text=canChoose;
    final related=selected.map(_linkedRoom).whereType<Room>()
        .where((room)=>room.id.source!='replay').toList();
    final available={
      'name':selected.any((e)=>e.label.isNotEmpty),
      'title':related.any((r)=>r.title.isNotEmpty),
      'roomId':related.isNotEmpty,
      'douyinId':related.any((r)=>r.id.source=='douyin' && r.publicHandle.isNotEmpty),
    };
    final labels=_journalLabels(context);
    final platforms=Map<String,String>.of(_names);
    WatchDocument document(List<WatchObservation> events) {
      final rows=projector!.journalRows(events,links,aliases:text,
          showNames:include.contains('name'),showTitles:include.contains('title'),
          showRoomIds:include.contains('roomId'),showHandles:include.contains('douyinId'));
      return WatchDocument(rows,{
        ...labels,'heading':include.isEmpty?labels['heading']!:labels['identified']!,
      },platforms);
    }
    _savingEvents=true;
    try {
      final accepted=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(
        builder:(context,draw)=>AlertDialog(scrollable:true,title:const AstraText('导出本地观看记录'),
          content:SizedBox(width:430,child:Column(crossAxisAlignment:CrossAxisAlignment.start,
              mainAxisSize:MainAxisSize.min,children:[
            AstraText('已选择 {count} 项',args:{'count':selected.length}),
            if (canChoose)
              Wrap(spacing:8,children:[
                for (final mode in [true,false])
                  ChoiceChip(label:Text(mode?'TXT':'JSON'),selected:text,
                      onSelected:(_)=>draw(()=>text=mode)),
              ]),
            if (text) Text(labels['numbering']!,style:Theme.of(context).textTheme.bodySmall),
            if (custom) ...[
              const SizedBox(height:6),
              for (final option in available.entries)
                if (option.value) CheckboxListTile(contentPadding:EdgeInsets.zero,
                    value:include.contains(option.key),title:Text(labels[option.key]!),
                    onChanged:(v)=>draw((){
                      if (v==true) { include.add(option.key); } else { include.remove(option.key); }
                    })),
              if (include.isNotEmpty)
                Semantics(liveRegion:true,child:AstraText('已包含可识别房间的信息。文件未加密，请妥善保管。',
                  style:TextStyle(color:Theme.of(context).colorScheme.error))),
            ],
            if (projector!=null && custom) ...[
              const SizedBox(height:10),
              DecoratedBox(decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHigh,
                  borderRadius:BorderRadius.circular(12)),
                child:Padding(padding:const EdgeInsets.all(12),child:Text(
                  document(selected.take(1).toList()).preview(text:text),
                  style:Theme.of(context).textTheme.bodySmall))),
            ],
          ])),
          actions:[
            TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx,false),child:const AstraText('取消')),
            FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const AstraText('保存到本机')),
          ])));
      if (!mounted || accepted!=true || revision!=_revision) return;
      final bool ok;
      if (projector!=null && custom) {
        final payload=await document(selected).write(text:text);
        if (!mounted || revision!=_revision || ModalRoute.isCurrentOf(context)==false) return;
        ok=await (text?report!:save)(payload);
      } else if (custom) {
        ok=await save((archive as JournalEditing).exportEvents(selected,links,
            showNames:include.contains('name'),showTitles:include.contains('title'),
            showRoomIds:include.contains('roomId'),showHandles:include.contains('douyinId')));
      } else {
        ok=await widget.s.exportJournal();
      }
      if (ok && mounted) notice(context,ClientWords.of(context,'已保存'));
    } catch (_) {
      if (mounted) notice(context,ClientWords.of(context,'导出失败，请检查本机存储空间或权限'));
    } finally {
      _savingEvents=false;
    }
  }
}

Map<String,String> _journalLabels(BuildContext context) {
  const keys={
    'heading':'本地观看记录（脱敏）','identified':'本地观看记录',
    'meaning':'时间表示本设备开始或停止观看，不代表主播的真实开播或关播时间。',
    'numbering':'房间序号仅在本文件内有效。',
    'room':'直播间','started':'开始观看','stopped':'停止观看',
    'name':'主播名','title':'最近保存的标题','roomId':'房间号','douyinId':'公开抖音号',
    'paused':'已暂停','changed':'切换直播间','failed':'播放失败','closed':'离开或切换了观看画面',
    'interrupted':'插播暂时切断了当前观看','completed':'回放已播放完毕',
    'offline':'当前直播源已离线','exitRequested':'准备退出客户端',
  };
  return keys.map((key,word)=>MapEntry(key,ClientWords.of(context,word)));
}
