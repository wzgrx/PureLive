part of '../astra_presentation.dart';

List<Widget> _playbackMemory(BuildContext context,Library store,bool tv,VoidCallback redraw) {
  final pins=PlaybackChoices(store);
  void update({bool? enabled,bool clear=false}) {
    try {
      pins.configure(on:enabled,clear:clear);
      redraw();
    } catch (_) {notice(context,'播放偏好未保存');}
  }
  Future<void> clear() async {
    final approved=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      scrollable:true,title:const Text('清除全部房间的播放偏好？'),
      content:Text('将清除 '+pins.count.toString()+' 个房间保存的画质和线路。全局设置、关注和观看记录会保留。'),
      actions:[
        TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx,false),child:const AstraText('取消')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const AstraText('清除')),
      ]));
    if(context.mounted && approved==true) update(clear:true);
  }
  return [
    _systemLine(tv,'记住房间画质和线路',()=>update(enabled:!pins.enabled),
        toggle:pins.enabled,value:'手动选择并出画后生效。关闭后使用全局设置。'),
    KeyedSubtree(key:const ValueKey('clearRoomChoices'),
        child:_systemLine(tv,'清除全部房间播放偏好',clear,icon:Icons.restart_alt,
            value:ClientWords.of(context,'共 {count} 个房间',args:{'count':pins.count}))),
  ];
}

// A platform may append its declared short edge or a gear number. Resolve
// just the known label and retain the original technical suffix verbatim.
String _qualityText(BuildContext context,String value) {
  final numbered=RegExp(r'^(FLV|HLS) · (\d+) 档(.*)$').firstMatch(value);
  if (numbered!=null) {
    final tier=ClientWords.of(context,'{index} 档',args:{'index':numbered[2]!});
    return numbered[1]!+' · '+tier+numbered[3]!;
  }
  final text=ClientWords.of(context,value);
  if (text!=value) return text;
  final at=value.indexOf(' · ');
  if (at<=0) return value;
  final base=value.substring(0,at);
  final label=ClientWords.of(context,base);
  return label==base?value:label+value.substring(at);
}

String _lineContainer(Line line) {
  if (line.audioFile!=null) return 'DASH';
  if (line.vodSequence!=null) return line.fragmentsOnly?'HLS · TS':'HLS · TS / MP4';
  final value=line.label.trim().toLowerCase();
  if (value=='fmp4') return 'HLS · fMP4';
  if (value=='llhls') return 'LL-HLS';
  if (value=='ts' && line.formatId=='hls') return 'HLS · TS';
  if (const {'mp4','hls','flv','ts','webm','rtmp','rtsp'}.contains(value)) {
    return value.toUpperCase();
  }
  return line.label;
}

/// Keep the advertised codec distinct from the decoder actually in use.
/// Menus and diagnostic copies never expose a media address or request query.
String _lineDetails(BuildContext context,Line line,{required bool includeQuality,required String site}) {
  final codec=videoCodecs[normalizedCodec(line.codec)]??line.codec;
  final container=_lineContainer(line);
  final slot=line.carousel;
  return <String>{
    if (includeQuality && line.quality.isNotEmpty) _qualityText(context,line.quality),
    if (slot!=null && slot.part>1) '第 '+slot.part.toString()+' 段',
    if (codec.isNotEmpty) codec,
    if (codec.isEmpty && line.requestedCodec.isNotEmpty)
      '请求 '+(videoCodecs[line.requestedCodec]??line.requestedCodec),
    if (container.isNotEmpty) container,
    if (line.declaredSize case final size?)
      size.width.toString()+'×'+size.height.toString(),
    if (line.declaredBitrate case final rate? when rate>0)
      (rate/1000000).toStringAsFixed(2)+' Mbps',
    if (includeQuality && site=='soop' && line.routeId!=null) line.routeId!,
    if (line.origin case final hint?) ClientWords.of(context,hint.label),
  }.join(' · ');
}

typedef _VideoItem=({String name,String details,bool current,bool enabled});

/// Freeze the menu at open time. Auto recovery may change the number and
/// order of lines while a dialog is visible.
class _VideoPicker extends StatelessWidget {
  const _VideoPicker(this.options,{this.prefix='',required this.tv,required this.quality,required this.reset});
  final String prefix;
  final List<_VideoItem> options;
  final bool tv,quality,reset;
  @override
  Widget build(BuildContext context) {
    final title=prefix+ClientWords.of(context,quality?'画质':'播放线路');
    final restore=quality?'恢复默认画质':'恢复自动选线';
    final colors=Theme.of(context).colorScheme;
    final picked=options.indexWhere((item)=>item.current && item.enabled);
    final index=picked<0?options.indexWhere((item)=>item.enabled):picked;
    Widget entry(int i) {
      final item=options[i];
      final first=i==index;
      void accept() {
        if (item.enabled) Navigator.pop(context,i);
      }
      final icon=!item.enabled?AstraIcons.lock:item.current?Icons.check:null;
      // Busy TV actions normally keep their traversal node. These rows are
      // unavailable for this entire menu, but must remain readable.
      if(tv) return ExcludeFocus(excluding:!item.enabled,child:_TvRow(item.name,accept,
          value:item.details.isEmpty?null:item.details,wrapTitle:true,
          autofocus:first,selected:item.current,enabled:item.enabled,icon:icon));
      return ListTile(
        autofocus:first,selected:item.current,enabled:item.enabled,onTap:item.enabled?accept:null,
        shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12)),
        selectedTileColor:colors.secondaryContainer,selectedColor:colors.onSecondaryContainer,
        title:Text(item.name),subtitle:item.details.isEmpty?null:Text(item.details),
        trailing:icon==null?null:Icon(icon),
      );
    }
    return ColoredBox(color:tv?_tvPanel:colors.surface,
      child:SingleChildScrollView(padding:const EdgeInsets.fromLTRB(12,10,12,16),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Padding(padding:const EdgeInsets.only(left:12),child:Row(children:[
            Expanded(child:Text(title,maxLines:2,overflow:TextOverflow.ellipsis,style:Theme.of(context).textTheme.titleMedium
                ?.copyWith(color:tv?_tvInk:null))),
            IconButton(tooltip:ClientWords.of(context,'关闭'),autofocus:index<0,color:tv?_tvInk:null,onPressed:()=>Navigator.pop(context),
                icon:const Icon(Icons.close)),
          ])),
          for(int i=0;i<options.length;i++) entry(i),
          if(reset)...[
            const Divider(),
            _systemLine(tv,restore,()=>Navigator.pop(context,-1),icon:Icons.restart_alt),
          ],
        ])));
  }
}

extension _RoomPicker on _Playing {
  Future<void> _pickMedia(bool quality) async {
    if(!mounted || leaving || _choosing || session.info==null) return;
    final restore=widget.s.televisionLayout?timeline.currentState?.activePicker:null;
    final original=room.id;
    final operation=_toolEpoch;
    final visit=remoteGeneration;
    _choosing=true;
    _hide?.cancel();
    try {
      await _choosePlayback(context,widget.s,session,quality:quality,
          current:()=>mounted && !leaving,retry:_retry,videoEnd:_videoBottom());
    } finally {
      _choosing=false;
      _rotation?.observe();
      if(mounted && !leaving && ModalRoute.of(context)?.isCurrent==true) {
        _reveal();
        if (restore!=null && visit==remoteGeneration && room.id==original && !floating && !locked) {
          final command=++_focusCommand;
          final decoder=session.active;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || leaving || !_front || !controls || floating || locked || _inApp ||
                operation!=_toolEpoch || command!=_focusCommand || visit!=remoteGeneration ||
                _onReplayShelf || !identical(decoder,session.active) || room.id!=original ||
                ModalRoute.isCurrentOf(context)!=true) return;
            final current=timeline.currentState;
            if (current!=null && current.visible) {
              current.restorePicker(restore);
            } else if (!_cinemaFocus.hasFocus && _cinemaFocus.canRequestFocus) {
              _cinemaFocus.requestFocus();
            }
          });
          WidgetsBinding.instance.ensureVisualUpdate();
        } else if (visit==remoteGeneration && !_onReplayShelf) {
          _cinemaFocus.requestFocus();
        }
        _advance.observe(session);
      }
    }
  }
}

/// Shared by the single-room player and every wall slot. Check ownership
/// again when a menu returns, including on reset and after network changes.
Future<void> _choosePlayback(BuildContext context,Services s,WatchSession session,{
  required bool quality,required bool Function() current,
  required Future<void> Function() retry,double? videoEnd,String prefix='',
}) async {
  final info=session.info;
  if(info==null || !current()) return;
  final selected=session.selected;
  if(selected<0 || selected>=info.lines.length) return;
  final variants=quality?info.levels:info.routes;
  final active=quality?info.currentLevel:info.currentRoute;
  final detailed=s.library.preference('detailedLines')==true;
  final local=<String,int>{};
  final missingTrack=<String>{};
  final pins=session.choices;
  final choice=pins.read(info.room);
  if(variants.isEmpty) {
    if(quality) {
      // Preview the actual destination. The selected transport, a pinned
      // route or an audio language can override the default codec in a tier.
      final groups=QualityOrder.groups(info.lines,session.preferredCodec,selected:selected);
      final active=info.lines[selected],track=active.audioIdentity;
      for (final entry in groups.entries) {
        final first=entry.value;
        if(first==selected) {
          local[entry.key]=selected;
          continue;
        }
        final aligned=track==null?null:
            info.audioIndex(track,route:active.routeId,tier:info.lines[first].tierKey);
        if (track!=null && aligned==null && info.lines[first].hlsPair!=null) {
          missingTrack.add(entry.key);
        }
        local[entry.key]=aligned??choice.select(info,QualityOrder.switchTier(info.lines,selected,first));
      }
    } else {
      // A CDN choice must never silently change quality. Preserve the real
      // decoder index while numbering visible lines within the current tier.
      for(final (i,line) in info.lines.indexed) {
        if(line.sameTier(info.lines[selected])) local[i.toString()]=i;
      }
    }
  }
  final keys=variants.isEmpty?local.keys.toList():variants.keys.toList();
  final items=<_VideoItem>[];
  for(final (i,key) in keys.indexed) {
    final item=info.lines[local[key]??selected];
    final label=variants[key]??(quality?QualityOrder.caption(info.lines,local[key]!):null);
    final details=variants.isEmpty
        ?_lineDetails(context,item,includeQuality:!quality,site:info.room.id.source)
        :quality?'':label??'';
    final chosen=variants.isNotEmpty?key==active:local[key]==selected;
    final automatic=chosen && session.automaticAudio;
    final audio=item.hlsPair;
    final track=quality || audio==null?'':' · '+audio.name;
    items.add((name:quality?_qualityText(context,label??key):
            ClientWords.of(context,'线路 {index}',args:{'index':i+1})+track,
        details:automatic?ClientWords.of(context,'音轨暂不可用，已切换自动音轨'):
            quality && info.internalLevels.contains(key)
            ?ClientWords.of(context,'此画质仅支持应用内播放')
            :quality && info.levelNotes.containsKey(key)?ClientWords.of(context,info.levelNotes[key]!):detailed?details:'',
        enabled:!quality || !info.unavailableLevels.contains(key),
        current:chosen));
  }
  try {
    final field=quality?ChoiceField.quality:ChoiceField.line;
    final reset=quality?choice.quality!=null:choice.line!=null;
    final picked=await _roomSheet<int>(context,
        _PlaybackChoices(ClientWords.of(context,quality?'画质':'播放线路'),
            _VideoPicker(items,quality:quality,tv:s.televisionLayout,prefix:prefix,reset:reset)),
        videoEnd:videoEnd,label:quality?'关闭画质选择':'关闭线路选择');
    if(!context.mounted || !current() || picked==null) return;
    if(!identical(session.info,info) || session.selected!=selected) {
      notice(context,ClientWords.of(context,'播放来源已更新，请重新选择'));
      return;
    }
    if(picked==-1) {
      session.resetChoice(field);
      if(session.stage!=Stage.paused) {
        await retry();
      } else {
        notice(context,'已清除选择，下次进房生效');
      }
      return;
    }
    final key=keys[picked];
    final same=variants.isNotEmpty?key==active:local[key]==selected;
    String? warning;
    if(same && (session.stage==Stage.playing || session.stage==Stage.paused)) {
      warning=await session.selectLine(session.selected,quality:quality);
    } else if(variants.isEmpty) {
      if (missingTrack.contains(key)) {
        warning='该画质没有当前音轨，已保留原画质';
      } else {
        warning=await session.selectLine(local[key]!,quality:quality);
      }
    } else {
      warning=await session.changeVariant(level:quality?key:null,route:quality?null:key);
    }
    if(context.mounted && current() && warning!=null) notice(context,ClientWords.of(context,warning));
  } catch (_) {
    if(context.mounted && current()) notice(context,'播放选择暂未保存，请重试');
  }
}
