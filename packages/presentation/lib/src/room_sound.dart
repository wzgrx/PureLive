part of '../astra_presentation.dart';

String _decibels(int value)=> (value>0?'+':'')+value.toString()+' dB';

/// The dialog owns a draft. Preview changes affect this session only, and
/// dismissal always reapplies the persisted gain to the active decoder.
Future<void> _roomTrim(BuildContext context,Library store,RoomId id,WatchSession session,
    {double? videoEnd,_Playing? player}) async {
  final audio=RoomAudio(store);
  final visit=player?.remoteGeneration;
  final mixer=player?.widget.s.televisionLayout==true;
  var level=player?.volume??100.0;
  var silent=player?.muted??false;
  var adjusted=false;
  var intent=player?._audioIntent;
  final global=audio.globalTrim;
  var draft=audio.overrideFor(id);
  var supported=true,serial=0;
  final owner=session.room?.id;
  bool current()=>context.mounted && owner==session.room?.id &&
      (player==null || (player.mounted && !player.leaving && player.remoteGeneration==visit));
  bool hasLevel()=>adjusted && player?._audioIntent==intent;
  double? preview()=>hasLevel()?(silent?0.0:level):null;
  try {
    final save=await _roomSheet<bool>(context,StatefulBuilder(builder:(ctx,draw) {
      Future<void> choose(int? value,{double? percent,bool? mute}) async {
        if(!current() || ModalRoute.isCurrentOf(ctx)!=true) return;
        final version=++serial;
        draw(() {
          draft=value;
          supported=true;
          if(percent!=null || mute!=null) {
            if(intent!=player?._audioIntent) level=player?.volume??level;
            intent=player?._audioIntent;
            adjusted=true;
            if(percent!=null && percent>0) level=percent;
            silent=mute??(percent==0);
          }
        });
        bool applied;
        try {applied=await session.adjustAudio(previewTrim:value??global,previewLevel:preview());}
        catch (_) {applied=false;}
        if(!ctx.mounted || version!=serial || !current()) return;
        if(!applied) draw(()=>supported=false);
      }
      final effective=draft??global;
      return Column(children:[
        Expanded(child:ListView(padding:const EdgeInsets.fromLTRB(20,12,20,20),children:[
          Row(children:[
            Expanded(child:AstraText('本房间音量增益',style:Theme.of(ctx).textTheme.titleLarge)),
            IconButton(tooltip:'取消',onPressed:()=>Navigator.pop(ctx,false),icon:const Icon(Icons.close)),
          ]),
          const SizedBox(height:12),
          const AstraText('只影响这个房间。增益过高可能导致失真。'),
          if(mixer)...[
            const SizedBox(height:16),
            Row(children:[
              const Expanded(child:AstraText('播放器音量')),
              Text((silent?0:level.round()).toString()+'%'),
            ]),
            Slider(autofocus:true,max:100,divisions:20,value:silent?0.0:level,
                semanticFormatterCallback:(v)=>v.round().toString()+'%',
                onChanged:(v)=>choose(draft,percent:v)),
            SwitchListTile(contentPadding:EdgeInsets.zero,title:const AstraText('静音'),
                value:silent,onChanged:(v)=>choose(draft,mute:v)),
          ],
          const SizedBox(height:24),
          Row(children:[
            Expanded(child:AstraText(draft==null?'跟随全局':'独立增益')),
            Text(_decibels(effective),style:TextStyle(color:Theme.of(ctx).colorScheme.primary,
                fontWeight:FontWeight.w700)),
          ]),
          Slider(autofocus:!mixer,min:-12,max:12,divisions:24,value:effective.toDouble(),
              semanticFormatterCallback:(v)=>v.round().toString()+' 分贝',
              onChanged:(v)=>choose(v.round())),
          ListTile(contentPadding:EdgeInsets.zero,title:const AstraText('恢复全局默认'),
            subtitle:Text(_decibels(global)),trailing:Icon(draft==null?Icons.check:Icons.restart_alt),
            onTap:draft==null?null:()=>choose(null)),
          if(!supported) const AstraText('当前输出未完整应用音量设置'),
        ])),
        Padding(padding:const EdgeInsets.all(12),child:OverflowBar(spacing:12,children:[
          TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const AstraText('取消')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const AstraText('完成')),
        ])),
      ]);
    }),videoEnd:videoEnd,label:'取消增益调整');
    if(save==true && current()) {
      try {
        final percent=preview();
        audio.setTrim(id,draft,level:percent);
        if(player!=null && current()) {
          player._acceptRoomMix(audio.trim(id),level:percent==null?null:level,silent:silent);
          if(adjusted && percent==null) notice(context,'音量已由其他控制端更新');
        }
      } catch (_) {if(context.mounted) notice(context,'音量未保存');}
    }
  } finally {
    serial++;
    if (session.room?.id==owner && player?.remoteGeneration==visit) {
      try { await session.adjustAudio(previewTrim:audio.trim(id)); } catch (_) {}
    }
  }
}

extension _RoomLevel on _Playing {
  RoomAudio get _audio=>RoomAudio(widget.s.library);
  void _restoreAudio(RoomId id) {
    final saved=_audio.level(id,desktop:widget.s.desktop!=null,television:widget.s.televisionLayout);
    volume=saved>0?saved:50;
    muted=saved==0 || _audio.silent;
    _trim=_audio.trim(id);
    _volumeDrag=null;
  }

  double get _effectiveLevel=>muted?0:volume;
  void _changeLevel(double level) {
    if(level.isFinite && level>0) volume=level.clamp(0.0,100.0).toDouble();
    muted=!level.isFinite || level<=0;
  }
  void _toggleSilence() {
    if(!mounted || locked || leaving) return;
    _updateView(()=>muted=!muted);
    rememberVolume();
    unawaited(applyVolume());
    _indicateSound();
  }
  void _indicateSound() {
    if(widget.s.desktop!=null && !floating && (seekable || _input.size.width<796)) {
      _input._tell(muted?'已静音':'音量  '+volume.round().toString()+'%');
    }
    _reveal();
  }
  Future<void> _editTrim() async {
    final id=room.id;
    _hide?.cancel();
    await _roomTrim(context,widget.s.library,id,session,videoEnd:_videoBottom(),player:this);
    if(mounted && !leaving) _reveal();
  }
  double? _videoBottom() {
    final box=_cinemaFocus.context?.findRenderObject();
    if(box is! RenderBox || !box.attached || !box.hasSize || full || systemFull) return null;
    final end=box.localToGlobal(Offset(0,box.size.height)).dy;
    return end.isFinite?end:null;
  }
}

/// A drag owns a hold only while this particular bar is mounted. Resizing
/// across the compact breakpoint can dispose it without a slider end event.
class _DesktopFader extends StatefulWidget {
  const _DesktopFader(this.room,{required super.key});
  final _Playing room;
  @override
  State<_DesktopFader> createState()=>_DesktopFaderState();
}
class _DesktopFaderState extends State<_DesktopFader> {
  _Playing get owner=>widget.room;
  late final int _visit;
  void _finish() {
    if(!identical(owner._volumeDrag,this)) return;
    owner._volumeDrag=null;
    if(!owner.mounted || owner.leaving) return;
    owner.rememberVolume();
    owner._armHide();
  }
  @override
  void dispose() {
    _finish();
    super.dispose();
  }
  @override
  void initState() {
    super.initState();
    _visit=owner.remoteGeneration;
  }
  @override
  Widget build(BuildContext context)=>SizedBox(width:248,child:Row(children:[
    IconButton(icon:Icon(owner.muted?AstraIcons.sound:AstraIcons.soundActive,color:Colors.white),
      tooltip:owner.muted?'取消静音 (M)':'静音 (M)',onPressed:owner._toggleSilence),
    Expanded(child:Slider(value:owner._effectiveLevel,max:100,activeColor:Colors.white,
      inactiveColor:Colors.white38,semanticFormatterCallback:(v)=>v.round().toString()+'%',
      onChangeStart:(_){
        if(_visit!=owner.remoteGeneration) return;
        owner._volumeDrag=this;
        owner._hide?.cancel();
      },
      onChanged:(v){
        if(_visit!=owner.remoteGeneration) return;
        owner._setFader(v);
        if(owner._volumeDrag==null) owner.queueVolume();
      },
      onChangeEnd:(_)=>_finish())),
    SizedBox(width:48,child:TextButton(style:TextButton.styleFrom(
        foregroundColor:Colors.white,padding:EdgeInsets.zero),onPressed:owner._enterLevel,
        child:FittedBox(fit:BoxFit.scaleDown,child:Text(owner._effectiveLevel.round().toString()+'%')))),
    IconButton(tooltip:'本房间音量增益  '+_decibels(owner._trim),
      onPressed:owner._editTrim,icon:const Icon(Icons.equalizer,color:Colors.white)),
  ]));
}

Widget _audioDefaults(BuildContext context,Services services,VoidCallback refresh) {
  final desktop=services.desktop!=null;
  final store=services.library;
  final audio=RoomAudio(store);
  final key=desktop?'defaultDesktopVolume':'defaultMobileVolume';
  final level=!desktop && store.preference(key)==null?100:audio.defaultLevel(desktop).round();
  return ListTile(key:const ValueKey('profileVolume'),leading:const Icon(AstraIcons.soundActive),
    title:const Text('默认音量与增益'),
    subtitle:Text((audio.silent?'进房静音 · ':'')+level.toString()+'% · '+_decibels(audio.globalTrim)),
    onTap:() async {
      var percent=level;
      var db=audio.globalTrim;
      var silent=audio.silent;
      final save=await _roomSheet<bool>(context,StatefulBuilder(builder:(ctx,draw)=>
        ListView(padding:const EdgeInsets.all(20),children:[
          Text('默认音量与增益',style:Theme.of(ctx).textTheme.titleLarge),
          const SizedBox(height:20),
          SwitchListTile(contentPadding:EdgeInsets.zero,title:const AstraText('进房静音'),
              subtitle:const Text('单间播放和多画面均生效，可在播放器内取消静音'),
              value:silent,onChanged:(v)=>draw(()=>silent=v)),
          if(!services.televisionLayout)...[
            Text((desktop?'桌面':'移动端')+'默认音量   '+percent.toString()+'%'),
            Slider(max:100,divisions:100,value:percent.toDouble(),
                onChanged:(v)=>draw(()=>percent=v.round())),
            const Text('单独调整过音量的房间会保留原设置。'),
            const SizedBox(height:20),
          ],
          Text('全局增益   '+_decibels(db)),
          Wrap(spacing:6,children:[for(final n in [0,3,6,9,12])
            ChoiceChip(label:Text(_decibels(n)),selected:db==n,onSelected:(_)=>draw(()=>db=n))]),
          const Text('下次进入房间生效。已设置独立增益的房间不受影响。'),
          const SizedBox(height:24),
          OverflowBar(spacing:8,children:[
            TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
            FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const AstraText('完成')),
          ]),
        ])),label:'关闭音量设置');
      if(save!=true || !context.mounted) return;
      if(!services.televisionLayout) store.setPreference(key,percent/100);
      store.setPreference('volumeBoostDb',db);
      store.setPreference('globalVolumeMute',silent);
      refresh();
    });
}
