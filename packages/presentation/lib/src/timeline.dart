part of '../astra_presentation.dart';

class _TimelineControls extends StatefulWidget {
  const _TimelineControls({
    super.key,
    required this.progress,
    required this.visible,
    this.annotations,this.textOptions,this.toggleComments,
    required this.paused,
    required this.full,
    required this.showPickers,
    required this.splitPickers,
    required this.onDrag,
    required this.pictureFocus,required this.television,
    this.episodes,this.adjacent,this.comments,this.recording=false,this.loadingEpisodes=false,
    this.frames,this.activeAction,this.clipPosition,
    required this.onAction,
  });
  final ReplayProgress progress;
  final bool visible;
  final VideoTextClock? annotations;
  final VoidCallback? textOptions;
  final void Function(VideoTextClock,bool)? toggleComments;
  final VoidCallback? episodes,comments;
  final ValueChanged<int>? adjacent;
  final bool recording,loadingEpisodes;
  final ({int current,int total})? clipPosition;
  final Future<FrameIndex?> Function()? frames;
  final FocusNode pictureFocus;
  final bool television;
  final bool paused, full,showPickers,splitPickers;
  final void Function(Object owner,bool held) onDrag;
  final ValueChanged<RoomAction> onAction;
  final RoomAction? activeAction;
  @override
  State<_TimelineControls> createState() => _TimelineControlsState();
}

class _TimelineControlsState extends State<_TimelineControls> {
  final _primary=FocusNode(debugLabel:'Replay actions');
  final _parts=FocusNode(debugLabel:'Choose episode');
  final _qualityButton=FocusNode(debugLabel:'Replay rendition');
  final _lineButton=FocusNode(debugLabel:'Replay transport');
  final _fullButton=FocusNode(debugLabel:'Replay window');
  FocusNode? _beforeTrack;
  RoomAction? get activePicker=>_qualityButton.hasFocus?RoomAction.quality:
      _lineButton.hasFocus?RoomAction.lines:null;
  bool get visible=>widget.visible;
  final _trackFocus=FocusNode(debugLabel:'Replay position');
  bool get trackFocused=>_trackFocus.hasPrimaryFocus;
  bool _trackRemote=false;
  final _rateButton=FocusNode(debugLabel:'Playback speed');
  final _captionButton=FocusNode(debugLabel:'Video subtitles');
  final _commentButton=FocusNode(debugLabel:'Video comments');
  final _bulletButton=FocusNode(debugLabel:'Video danmaku');
  FocusNode get textTrigger=>_bulletButton.hasFocus?_bulletButton:_captionButton;
  final _scrub=ReplayScrub();
  StreamSubscription<void>? _updates,_optionUpdates;
  Timer? _remoteEnd;
  PhysicalKeyboardKey? _remoteKey;
  final _trackPointers=<int>{};
  bool _trackCancelled=false;
  DateTime? _nextPreview;
  FrameIndex? _frames;
  int? _hover;
  bool _fetching=false;
  int _media=0,_rateRequest=0;
  int _command=0;
  bool _warnedPausedSeek=false;
  (int,int,double)? _drawnClock;
  (int,int,double) get _controlClock=>(clock.chapterTarget,duration,speed);

  void _warnPausedSeek() {
    if (_warnedPausedSeek || !widget.visible || !widget.paused || !clock.pausedSeekFailed) return;
    final owner=clock;
    _warnedPausedSeek=true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(clock,owner)) return;
      if (!owner.pausedSeekFailed || !widget.visible || !widget.paused ||
          ModalRoute.isCurrentOf(context)!=true) {
        _warnedPausedSeek=false;
        return;
      }
      notice(context,ClientWords.of(context,'回放跳转失败，请重试或切换线路'));
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  ReplayProgress get clock=>widget.progress;
  int get duration=>clock.chapterLength;
  double get speed=>clock.speed;
  bool get previewing=>_scrub.input!=null;
  bool get pictureActive=>_scrub.input==ReplayInput.picture;
  bool get remoteActive=>_scrub.input==ReplayInput.remote;
  bool get hovering=>_hover!=null;

  @override
  void initState() {
    super.initState();
    _observe();
  }

  void _observeOptions() {
    _optionUpdates?.cancel().ignore();
    final text=widget.annotations;
    _optionUpdates=text?.changes.listen((_) {
      if (mounted && widget.visible && identical(widget.annotations,text)) setState((){});
    });
  }

  void _observe() {
    final progress=clock;
    _observeOptions();
    _warnedPausedSeek=false;
    _warnPausedSeek();
    _updates=progress.changes.listen((_) {
      if (!mounted || !identical(clock,progress)) return;
      _warnPausedSeek();
      // Keep the media and subtitle clocks running while a paused or
      // buffering player reports the same position. Only redraw changed UI.
      if (widget.visible && !previewing && _drawnClock!=_controlClock) setState((){});
    });
  }

  // A retired timeline may finish a frame after its replacement starts a
  // drag. Only the matching gesture can release the room's controls.
  Object? _hold;

  void _holdControls() {
    final owner=Object();
    _hold=owner;
    widget.onDrag(owner,true);
  }

  void _releaseControls({bool afterFrame=false}) {
    final owner=_hold;
    if (owner==null) return;
    _hold=null;
    final release=widget.onDrag;
    if (afterFrame) {
      WidgetsBinding.instance.addPostFrameCallback((_)=>release(owner,false));
    } else {
      release(owner,false);
    }
  }

  void _clearFrames() {
    _media++;
    _frames=null;
    _fetching=false;
    _nextPreview=null;
  }

  void _retire() {
    _releaseControls(afterFrame:true);
    _clearFrames();
    _rateRequest++;
    _command++;
    _remoteEnd?.cancel();
    _remoteKey=null;
    _beforeTrack=null;
    _trackPointers.clear();
    _trackCancelled=false;
    _scrub.clear();
    _updates?.cancel().ignore();
    _optionUpdates?.cancel().ignore();
    _optionUpdates=null;
    _hover=null;
  }

  @override
  void didUpdateWidget(_TimelineControls old) {
    super.didUpdateWidget(old);
    if (!identical(old.progress,clock)) {
      _retire();
      _observe();
    } else {
      // A rendition change can replace the part metadata while keeping the
      // same seek controller. Retire the sheet, not the user's current drag.
      if (!widget.visible) _hover=null;
      if (old.visible!=widget.visible || old.paused!=widget.paused) _warnPausedSeek();
      if (old.frames!=widget.frames) {
        _clearFrames();
        if (previewing || hovering) unawaited(_preview());
      }
      if (!identical(old.annotations,widget.annotations)) _observeOptions();
    }
  }

  @override
  void dispose() {
    _retire();
    _primary.dispose();
    _parts.dispose();
    _qualityButton.dispose();
    _lineButton.dispose();
    _fullButton.dispose();
    _trackFocus.dispose();
    _rateButton.dispose();
    _captionButton.dispose();
    _commentButton.dispose();
    _bulletButton.dispose();
    super.dispose();
  }

  Future<void> _preview() async {
    final load=widget.frames,owner=clock;
    if (owner.closed || _fetching || _frames!=null || load==null ||
        _nextPreview?.isAfter(DateTime.now())==true) return;
    final media=_media;
    _fetching=true;
    try {
      final frames=await load().timeout(const Duration(seconds:8));
      if (mounted && media==_media && identical(clock,owner) && !owner.closed) {
        setState(()=>_frames=frames);
      }
    } catch (_) {
      // The time label remains available without a storyboard.
    } finally {
      if (mounted && media==_media) {
        _fetching=false;
        if (_frames==null) _nextPreview=DateTime.now().add(const Duration(seconds:15));
      }
    }
  }

  bool get episodeFocused=>_parts.hasFocus;
  bool get fullscreenFocused=>_fullButton.hasFocus;
  void restoreFullscreen()=>_focusAction(_fullButton);

  void focusActions() {
    if (_primary.context!=null && _primary.canRequestFocus) _primary.requestFocus();
  }

  void restoreEpisodeFocus()=>_restoreAction(_parts);

  // Called after the new timeline has laid out, including after a real
  // decoder replacement. No FocusNode crosses a media handoff.
  void restorePicker(RoomAction action) {
    _focusAction(action==RoomAction.lines?_lineButton:_qualityButton);
  }

  void _focusAction(FocusNode button) {
    final target=button.context;
    if (target==null || !target.mounted || !button.canRequestFocus) {
      focusActions();
      return;
    }
    button.requestFocus();
    unawaited(Scrollable.ensureVisible(target,alignment:.5));
  }

  // D-pad and paired controls share the path between the two rows.
  // Directional navigation inside the toolbar never seeks the video.
  bool focusTrack() {
    if (!mounted || !widget.visible || !widget.television || clock.closed ||
        duration<=0 || _trackFocus.context==null || !_trackFocus.canRequestFocus) return false;
    final previous=FocusManager.instance.primaryFocus;
    if (previous!=null && !trackFocused && !widget.pictureFocus.hasPrimaryFocus &&
        previous.ancestors.contains(widget.pictureFocus)) _beforeTrack=previous;
    _trackFocus.requestFocus();
    return true;
  }

  void leaveTrack() {
    final target=_beforeTrack;
    _beforeTrack=null;
    if (target!=null && target.context?.mounted==true && target.canRequestFocus &&
        target.ancestors.contains(widget.pictureFocus)) {
      target.requestFocus();
      unawaited(Scrollable.ensureVisible(target.context!,alignment:.5));
    } else {
      focusActions();
    }
  }

  void _restoreAction(FocusNode button) {
    final owner=clock;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || owner.closed || !identical(owner,clock) || !widget.visible ||
          ModalRoute.isCurrentOf(context)!=true) return;
      final target=button.context;
      if (target==null || !button.canRequestFocus) {
        focusActions();
        return;
      }
      button.requestFocus();
      unawaited(Scrollable.ensureVisible(target,alignment:.5));
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> seek(int ms) async {
    if (duration<=0 || clock.closed) return;
    if (clock.pausedSeekFailed) {
      notice(context,ClientWords.of(context,'回放跳转失败，请重试或切换线路'));
      return;
    }
    final request=++_command,owner=clock;
    final ok=await owner.seekChapter(ms);
    if (!mounted || request!=_command || !identical(clock,owner) || owner.closed) return;
    if (!ok && !owner.ended && !owner.pausedSeekFailed) notice(context,ClientWords.of(context,'当前文件暂时无法定位'));
  }

  void jump(int seconds) {
    if (previewing) cancel();
    unawaited(seek(clock.chapterTarget+seconds*1000));
  }

  bool start(ReplayInput mode) {
    if (duration<=0 || clock.closed || _hold!=null || previewing || ModalRoute.isCurrentOf(context)!=true) return false;
    _remoteEnd?.cancel();
    _scrub.begin(mode,clock.chapterTarget,duration);
    _hover=null;
    _holdControls();
    unawaited(_preview());
    setState((){});
    return true;
  }

  void remoteStep(int direction,PhysicalKeyboardKey key,{required bool repeat}) {
    if (repeat && (!remoteActive || key!=_remoteKey)) return;
    if (!remoteActive) {
      if (!start(ReplayInput.remote)) return;
      _trackRemote=trackFocused;
    }
    _remoteKey=key;
    setState(()=>_scrub.step(direction));
    _remoteEnd?.cancel();
    _remoteEnd=Timer(const Duration(seconds:1),(){
      if (!mounted || !remoteActive || _remoteKey!=key) return;
      if (ModalRoute.isCurrentOf(context)!=true || !_ownsFocus()) {
        cancel();
      } else {
        finish(ReplayInput.remote);
      }
    });
  }

  bool _ownsFocus()=>_trackRemote?trackFocused:widget.pictureFocus.hasFocus;

  bool remoteUp(int direction,KeyEvent event) {
    if (!remoteActive) return false;
    if (_remoteKey!=event.physicalKey || _scrub.direction!=direction) return true;
    if (event.synthesized || !_ownsFocus()) {
      cancel();
    } else {
      finish(ReplayInput.remote);
    }
    return true;
  }

  void slide(double delta,double width) {
    if (pictureActive) setState(()=>_scrub.picture(delta,width));
  }

  void cancelPicture() {
    if (pictureActive) cancel();
  }

  bool cancel() {
    _remoteEnd?.cancel();
    _remoteKey=null;
    if (!previewing && _hover==null) return false;
    final held=previewing;
    if (_scrub.input==ReplayInput.slider && _trackPointers.isNotEmpty) _trackCancelled=true;
    setState((){
      _scrub.clear();
      _hover=null;
    });
    if (held) _releaseControls();
    return held;
  }

  void finish(ReplayInput owner) {
    if (_scrub.input!=owner) return;
    if (clock.closed || ModalRoute.isCurrentOf(context)!=true) {
      cancel();
      return;
    }
    _remoteEnd?.cancel();
    _remoteKey=null;
    final next=_scrub.take();
    _releaseControls();
    setState((){});
    if (next!=null) unawaited(seek(next));
  }

  // Cancellation is sticky for the rest of a physical drag. A Slider can
  // deliver more onChanged calls after Back or a second finger interrupts it.
  void _trackDown(PointerDownEvent event) {
    if (_trackPointers.isEmpty) _trackCancelled=previewing && _scrub.input!=ReplayInput.slider;
    _trackPointers.add(event.pointer);
    if (event.kind==ui.PointerDeviceKind.mouse && _trackFocus.canRequestFocus && !previewing) {
      _trackFocus.requestFocus();
    }
    if (_trackPointers.length>1) {
      _trackCancelled=true;
      if (_scrub.input==ReplayInput.slider) cancel();
    }
  }

  void _trackEnd(PointerEvent event) {
    if (!_trackPointers.remove(event.pointer)) return;
    if (event is PointerCancelEvent) {
      _trackCancelled=true;
      if (_scrub.input==ReplayInput.slider) cancel();
    }
    if (_trackPointers.isEmpty && _trackCancelled) {
      scheduleMicrotask((){
        if (mounted && _trackPointers.isEmpty) _trackCancelled=false;
      });
    }
  }

  void _trackChanged(double value) {
    if (_trackCancelled) return;
    if (_scrub.input==ReplayInput.slider) {
      setState(()=>_scrub.moveTo(value.round()));
    }
  }

  void interruptTouches() {
    // The other finger may be on the video or a neighbouring button and
    // never reach the Slider's own pointer listener.
    if (_trackPointers.isNotEmpty) _trackCancelled=true;
    if (pictureActive || _scrub.input==ReplayInput.slider) cancel();
  }

  Widget _positionBar(double progress) {
    final owner=clock;
    final total=duration;
    final enabled=total>0 && !clock.closed;
    final elapsed=progress.round().clamp(0,total).toInt();
    final focused=trackFocused;
    final position=_duration(Duration(milliseconds:elapsed));
    final length=_duration(Duration(milliseconds:total));
    String adjacent(int seconds)=>_duration(Duration(milliseconds:
        (elapsed+seconds*1000).clamp(0,total).toInt()))+' / '+length;
    final canBack=enabled && !previewing && elapsed>0;
    final canForward=enabled && !previewing && elapsed<total;
    final edge=focused ? Colors.white : Colors.transparent;
    // Give arrows, accessibility adjustments and the paired controller the
    // same ten-second step. A default Slider percentage on a twelve-hour
    // recording otherwise skips several minutes with a single action.
    return Focus(
      focusNode:_trackFocus,canRequestFocus:enabled,includeSemantics:false,
      onFocusChange:(value) {
        if (!mounted) return;
        if (!value && _trackRemote && remoteActive) cancel();
        setState((){});
      },
      child:Semantics(
        container:true,slider:true,enabled:enabled,focusable:enabled,focused:focused,
        label:ClientWords.of(context,'回放进度'),value:position+' / '+length,
        hint:widget.television || !enabled?null:ClientWords.of(context,'横滑快进或快退，上滑取消'),
        increasedValue:canForward?adjacent(10):null,decreasedValue:canBack?adjacent(-10):null,
        onIncrease:canForward?()=>jump(10):null,onDecrease:canBack?()=>jump(-10):null,
        child:DecoratedBox(
          position:DecorationPosition.foreground,
          decoration:BoxDecoration(borderRadius:BorderRadius.circular(12),
            border:Border.all(color:edge,width:2)),
          child:Listener(
            key:ObjectKey(clock),
            onPointerDown:_trackDown,onPointerUp:_trackEnd,onPointerCancel:_trackEnd,
            child:ExcludeSemantics(child:ExcludeFocus(child:Slider(
              padding:const EdgeInsets.symmetric(horizontal:12),
              value:elapsed.toDouble(),max:enabled?total.toDouble():1,
              onChangeStart:(_) {
                if (mounted && identical(clock,owner) && !_trackCancelled) start(ReplayInput.slider);
              },
              onChangeEnd:(value) {
                // A quick reversal can end on the Slider's last painted
                // value. Flutter can omit that final onChanged callback.
                if (!mounted || !identical(clock,owner) || _trackCancelled ||
                    _scrub.input!=ReplayInput.slider) return;
                _scrub.moveTo(value.round());
                finish(ReplayInput.slider);
              },
              onChanged:enabled?(value) {
                if (mounted && identical(clock,owner)) _trackChanged(value);
              }:null,
            ))),
          ),
        ),
      ),
    );
  }

  Future<void> rates() async {
    if (previewing) cancel();
    if (_hold!=null || clock.closed) return;
    final ticket=++_rateRequest;
    final owner=clock;
    _holdControls();
    final television=widget.television;
    final returnToButton=television && _rateButton.hasFocus;
    final double? result;
    try {
      result = await showModalBottomSheet<double>(
        context: context,
        showDragHandle: !television,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (_) => _ReplayRateSheet(owner.speed,television:television),
      );
    } finally {
      if (mounted && ticket==_rateRequest) _releaseControls();
    }
    if (!mounted || ticket!=_rateRequest || !identical(clock,owner)) return;
    if (returnToButton) _restoreAction(_rateButton);
    if (result==null || owner.closed) return;
    final applied=await owner.changeSpeed(result);
    if (mounted && identical(clock,owner) && !owner.closed && !applied && ticket==_rateRequest) {
      notice(context,ClientWords.of(context,'当前解码器不支持该倍速'));
    }
  }

  Widget _replayActions(BuildContext context,Widget actions) {
    if (!widget.television) return actions;
    // A focus ring needs contrast over both bright footage and a black player.
    // Use the same physical area for repeat presses when focus changes.
    final style=ButtonStyle(
      minimumSize:const WidgetStatePropertyAll(Size(48,48)),
      padding:const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal:8)),
      foregroundColor:const WidgetStatePropertyAll(Colors.white),
      backgroundColor:WidgetStateProperty.resolveWith((states)=>
          states.contains(WidgetState.focused)?_tvActiveColor(context):Colors.transparent),
      side:WidgetStateProperty.resolveWith((states)=>BorderSide(
          width:2.5,color:states.contains(WidgetState.focused)?_tvInk:Colors.transparent)),
    );
    return Shortcuts(shortcuts:<ShortcutActivator,Intent>{
      SingleActivator(LogicalKeyboardKey.select,includeRepeats:false):ActivateIntent(),
      SingleActivator(LogicalKeyboardKey.enter,includeRepeats:false):ActivateIntent(),
      SingleActivator(LogicalKeyboardKey.numpadEnter,includeRepeats:false):ActivateIntent(),
      SingleActivator(LogicalKeyboardKey.gameButtonA,includeRepeats:false):ActivateIntent(),
    },child:IconButtonTheme(data:IconButtonThemeData(style:style),
       child:TextButtonTheme(data:TextButtonThemeData(style:style),child:actions)));
  }

  @override
  Widget build(BuildContext context) {
    String label(String key)=>ClientWords.of(context,key);
    _drawnClock=_controlClock;
    final progress=(_scrub.target??clock.chapterTarget).toDouble();
    final time = _duration(Duration(milliseconds: progress.round()));
    final preview=clock.closed || duration<=0?null:_scrub.target??_hover;
    final clip=widget.clipPosition;
    final clipLabel=clip==null?null:ClientWords.of(context,'第 {current} / {total} 段',
        args:{'current':clip.current,'total':clip.total});
    return Material(
      color: Colors.transparent,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.transparent, Colors.black87],
          ),
        ),
        child: IconTheme(
          data: const IconThemeData(color: Colors.white),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (preview != null)
                Flexible(child:_SeekCard(_frames,preview,
                    offset:previewing?_scrub.offset:null,step:remoteActive?_scrub.stride:null,
                    picture:pictureActive)),

              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Flexible(flex:2,child:FittedBox(fit:BoxFit.scaleDown,
                      child:Text(time,style:const TextStyle(color:Colors.white,fontSize:11)))),
                    Expanded(flex:6,
                      child: SizedBox(
                        height: 36,
                        child:LayoutBuilder(builder:(context,box) => MouseRegion(
                          onExit:(_) { if (mounted && _hover != null) setState(() => _hover = null); },
                          onHover:(event) {
                            if (!widget.visible || clock.closed || previewing || duration<=0 || box.maxWidth<=0) return;
                            unawaited(_preview());
                            final ratio=((event.localPosition.dx-12)/math.max(1,box.maxWidth-24)).clamp(0.0,1.0);
                            final fraction=Directionality.of(context)==ui.TextDirection.rtl ? 1-ratio : ratio;
                            final value=(duration*fraction).round();
                            if (_hover!=value) setState(()=>_hover=value);
                          },
                          child:_positionBar(progress),
                        )),
                      ),
                    ),
                    Flexible(flex:2,child:FittedBox(fit:BoxFit.scaleDown,
                      child:Text(_duration(Duration(milliseconds:duration)),
                        style:const TextStyle(color:Colors.white,fontSize:11)))),
                  ],
                ),
              ),
              Focus(
                canRequestFocus:false,
                onKeyEvent:(_,e) {
                  if (e.synthesized || e is KeyUpEvent) return KeyEventResult.ignored;
                  if (e.logicalKey==LogicalKeyboardKey.arrowUp) {
                    if (e is KeyDownEvent && !focusTrack()) widget.pictureFocus.requestFocus();
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child:LayoutBuilder(builder:(context,box) {
                  final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0,2.0);
                  final comments=widget.comments;
                  final text=widget.annotations;
                  final fixed=2*48+(widget.episodes!=null?48:0)+(comments!=null?48:0)+(text!=null?48:0);
                  final rateWidth=(70*scale).clamp(62.0,math.max(62.0,box.maxWidth-fixed-48));
                  final hd = widget.showPickers;
                  // Keep the primary replay controls on screen. Very narrow
                  // windows retain the same action in the player menu.
                  final compose=widget.full && !widget.television &&
                      box.maxWidth>=fixed+rateWidth+(hd?48:0)+48;
                  final width=fixed+rateWidth+(compose?48:0);
                  final split = hd && widget.splitPickers && (widget.television || box.maxWidth>=width+96);
                  final requiredWidth=width+(split?96:hd?48:0);
                  final adjacent=widget.adjacent!=null && box.maxWidth>=requiredWidth+96;
                  final expandedText=text!=null && box.maxWidth>=requiredWidth+(adjacent?96:0)+48;
                  final actionWidth=requiredWidth+(adjacent?96:0)+(expandedText?48:0);
                  final skip=box.maxWidth>=actionWidth+96;
                  final actions=Row(mainAxisAlignment:MainAxisAlignment.spaceEvenly,children:[
                    if(adjacent) IconButton(tooltip:label(widget.recording?'上一段':'上一集'),
                      onPressed:widget.recording && (clip==null || clip.current<=1)?null:()=>widget.adjacent!(-1),
                      disabledColor:Colors.white38,icon:const Icon(AstraIcons.previous)),
                    IconButton(focusNode:_primary,tooltip:label(widget.paused ? '播放' : '暂停'),
                      onPressed:() => widget.onAction(RoomAction.playPause),
                      icon:Icon(widget.paused ? AstraIcons.play : AstraIcons.playActive)),
                    if(adjacent) IconButton(tooltip:label(widget.recording?'下一段':'下一集'),
                      onPressed:widget.recording && (clip==null || clip.current>=clip.total)?null:()=>widget.adjacent!(1),
                      disabledColor:Colors.white38,icon:const Icon(AstraIcons.next)),
                    if (skip) ...[
                      IconButton(tooltip:label('后退 10 秒'),onPressed:() => jump(-10),icon:const Icon(AstraIcons.rewind)),
                      IconButton(tooltip:label('快进 10 秒'),onPressed:() => jump(10),icon:const Icon(AstraIcons.seekAhead)),
                    ],
                    if (widget.episodes != null)
                      IconButton(focusNode:_parts,onPressed:widget.episodes,
                        tooltip:widget.loadingEpisodes?label('正在读取分集，点击取消'):
                            !widget.recording?label('选择分集'):clipLabel==null?label('选择录制文件'):
                                label('选择录制文件')+' · '+clipLabel,
                        padding:clip==null?null:const EdgeInsets.all(4),
                        icon:widget.loadingEpisodes?const AstraActivity(size:20,color:Colors.white):
                            clip==null?const Icon(AstraIcons.episodes):
                            SizedBox(width:40,height:36,child:Column(mainAxisAlignment:MainAxisAlignment.center,
                              children:[
                                const Icon(AstraIcons.episodes,size:18),
                                Flexible(child:FittedBox(fit:BoxFit.scaleDown,child:ExcludeSemantics(
                                  child:Text(clip.current.toString()+' / '+clip.total.toString(),
                                    maxLines:1,style:const TextStyle(fontSize:11,height:1.15,color:Colors.white))))),
                              ]))),
                    Flexible(child:TextButton(focusNode:_rateButton,onPressed:rates,child:FittedBox(fit:BoxFit.scaleDown,
                      child:Text(speed.toString() + '×',semanticsLabel:label('播放速度')+' '+speed.toString()+'×',
                        style:const TextStyle(color:Colors.white))))),
                    if (split) ...[
                      IconButton(focusNode:_qualityButton,tooltip:label('画质'),onPressed:() => widget.onAction(RoomAction.quality),
                        icon:Icon(widget.activeAction==RoomAction.quality?AstraIcons.qualityActive:AstraIcons.quality)),
                      IconButton(focusNode:_lineButton,tooltip:label('线路'),onPressed:() => widget.onAction(RoomAction.lines),
                        icon:Icon(widget.activeAction==RoomAction.lines?AstraIcons.lineActive:AstraIcons.line)),
                    ] else if (hd)
                      PopupMenuButton<RoomAction>(tooltip:label('画质与线路'),
                        icon:Icon(switch(widget.activeAction) {
                          RoomAction.lines=>AstraIcons.lineActive,
                          RoomAction.quality=>AstraIcons.qualityActive,
                          _=>AstraIcons.quality,
                        }),
                        onSelected:widget.onAction,itemBuilder:(_)=>const [
                          PopupMenuItem(value:RoomAction.quality,child:AstraText('画质')),
                          PopupMenuItem(value:RoomAction.lines,child:AstraText('线路')),
                        ]),
                    if (text!=null) ...[
                      if (expandedText)
                        IconButton(focusNode:_bulletButton,tooltip:label(text.commentsEnabled?'关闭视频弹幕':'开启视频弹幕'),
                          onPressed:() {
                            if (!text.globalChat || text.portraitHidden) {
                              widget.textOptions?.call();
                            } else {
                              widget.toggleComments?.call(text,!text.commentsEnabled);
                            }
                          },
                          icon:Icon(text.commentsEnabled?AstraIcons.danActive:AstraIcons.dan)),
                      IconButton(focusNode:_captionButton,onPressed:widget.textOptions,
                        tooltip:label(text.hasCaptions?'字幕与视频弹幕':expandedText?'弹幕设置':'视频弹幕'),
                        icon:Icon(text.hasCaptions
                            ? (text.showCaptions && text.subtitleState==VideoTextStatus.ready?
                                AstraIcons.captionsActive:AstraIcons.captions)
                            : expandedText?AstraIcons.tune:
                              (text.commentsEnabled?AstraIcons.danActive:AstraIcons.dan))),
                    ],
                    if (comments!=null)
                      IconButton(focusNode:_commentButton,tooltip:label('视频评论'),onPressed:comments,icon:const Icon(AstraIcons.discussion)),
                    if (compose) IconButton(tooltip:label('发送本地弹幕'),
                      onPressed:()=>widget.onAction(RoomAction.compose),icon:const Icon(AstraIcons.sendActive)),
                    IconButton(focusNode:_fullButton,tooltip:label(widget.full?'退出全屏':'全屏'),onPressed:() => widget.onAction(RoomAction.full),
                      icon:Icon(widget.full ? AstraIcons.fullActive : AstraIcons.full)),
                  ]);
                  final toolbar=_replayActions(context,actions);
                  if (box.maxWidth>=actionWidth) return toolbar;
                  return SingleChildScrollView(scrollDirection:Axis.horizontal,
                    child:SizedBox(width:actionWidth.toDouble(),child:toolbar));
                }),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Keep edits local to the route, including its closing animation. The paired
// remote can replace the controller value without a TextField.onChanged event.
class _ReplayRateSheet extends StatefulWidget {
  const _ReplayRateSheet(this.speed,{required this.television});
  final double speed;
  final bool television;

  @override
  State<_ReplayRateSheet> createState()=>_ReplayRateSheetState();
}

class _ReplayRateSheetState extends State<_ReplayRateSheet> {
  static const _presets=<double>[.25,.5,.75,1,1.25,1.5,1.75,2,2.5,3,3.5,4];
  static final _decimal=RegExp(r'^(?:\d+(?:[.,]\d*)?|[.,]\d+)$');
  final _focus=FocusNode(debugLabel:'Replay rate');
  late final _input=TextEditingController(text:widget.speed.toStringAsFixed(2));
  late final _initial=_presets.reduce((a,b)=>
      (widget.speed-a).abs()<=(widget.speed-b).abs()?a:b);
  bool _applying=false;

  double? get _rate {
    final text=_input.text.trim();
    if (!_decimal.hasMatch(text)) return null;
    final value=double.tryParse(text.replaceAll(',','.'));
    if (value==null || !value.isFinite || value<.25 || value>4) return null;
    final steps=(value*20).round();
    return (value*20-steps).abs()<.000001?steps/20:null;
  }

  void _choose(double value) {
    final text=value.toStringAsFixed(2);
    _input.value=TextEditingValue(text:text,selection:TextSelection.collapsed(offset:text.length));
  }

  void _apply() {
    if (!mounted || _applying || ModalRoute.isCurrentOf(context)!=true) return;
    final value=_rate;
    if (value==null) return;
    _applying=true;
    Navigator.pop(context,value);
  }

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title=ClientWords.of(context,'播放速度');
    final television=widget.television;
    return _PlaybackChoices(title,Padding(
      padding:EdgeInsets.only(bottom:MediaQuery.viewInsetsOf(context).bottom),
      child:ConstrainedBox(
        constraints:BoxConstraints(maxHeight:MediaQuery.sizeOf(context).height*.78),
        child:SingleChildScrollView(
          padding:EdgeInsets.fromLTRB(16,television?16:0,16,16),
          child:ValueListenableBuilder<TextEditingValue>(valueListenable:_input,builder:(ctx,_,_) {
            final valid=_rate;
            final picked=valid??widget.speed;
            void step(int offset)=>_choose(((picked*20).round()+offset).clamp(5,80)/20);
            return Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,
              children:[
                Text(title,style:Theme.of(ctx).textTheme.titleLarge),
                const SizedBox(height:14),
                Wrap(spacing:8,runSpacing:4,children:[
                  for (final v in _presets)
                    ChoiceChip(
                      autofocus:television && v==_initial,
                      showCheckmark:false,selected:valid==v,
                      onSelected:(_)=>_choose(v),label:Text(v.toString()+'×'),
                    ),
                ]),
                Slider(
                  value:picked,min:.25,max:4,divisions:75,
                  semanticFormatterCallback:(v)=>title+' '+v.toStringAsFixed(2)+'×',
                  onChanged:(v)=>_choose((v*20).round()/20),
                ),
                TextField(
                  controller:_input,focusNode:_focus,textAlign:TextAlign.center,
                  keyboardType:const TextInputType.numberWithOptions(decimal:true),
                  textInputAction:TextInputAction.done,
                  decoration:InputDecoration(
                    isDense:true,labelText:ClientWords.of(ctx,'播放倍速'),suffixText:'×',
                    errorText:valid==null?'0.25–4.00 · ±0.05':null,errorMaxLines:2,
                  ),
                  onSubmitted:(_)=>_apply(),
                ),
                Wrap(alignment:WrapAlignment.end,spacing:8,children:[
                  TextButton(onPressed:()=>step(-1),child:const Text('−0.05')),
                  TextButton(onPressed:()=>step(1),child:const Text('+0.05')),
                  TextButton(onPressed:()=>_choose(1),child:const AstraText('恢复默认')),
                  FilledButton(onPressed:valid==null?null:_apply,child:const AstraText('应用')),
                ]),
              ]);
          }),
        ),
      ),
    ),input:_focus,editor:_input,onSubmit:_apply);
  }
}

class _SeekCard extends StatelessWidget {
  const _SeekCard(this.index,this.position,{this.offset,this.step,this.picture=false});
  final bool picture;
  final int? offset,step;
  final FrameIndex? index;
  final int position;
  @override
  Widget build(BuildContext context) {
    final board = index;
    final frame = board?.find(position);
    final delta=offset;
    final stamp=_duration(Duration(milliseconds:position));
    final change=delta==null || delta==0?null:
        (delta>0?'+':'−')+_duration(Duration(milliseconds:delta.abs()));
    final label=[
      ClientWords.of(context,'定位至 {time}',args:{'time':stamp}),
      if (change!=null) change,
      if (step!=null) ClientWords.of(context,'每次 {seconds} 秒',args:{'seconds':step!}),
      if (picture) ClientWords.of(context,'上滑取消'),
    ].join(' · ');
    return LayoutBuilder(builder:(ctx,box) {
      // Preserve the scaled destination before spending space on hints
      // or a thumbnail. A narrow picture must still show the full clock.
      final style=DefaultTextStyle.of(ctx).style.merge(
          const TextStyle(fontSize:12,height:1.2,color:Colors.white));
      final measure=TextPainter(text:TextSpan(text:label,style:style),maxLines:1,
          textScaler:MediaQuery.textScalerOf(ctx),textDirection:Directionality.of(ctx))..layout();
      var shown=label;
      if (measure.width+20>box.maxWidth) {
        shown=stamp;
        if (change!=null) {
          final short=stamp+' · '+change;
          measure.text=TextSpan(text:short,style:style);
          measure.layout();
          if (measure.width+20<=box.maxWidth) shown=short;
        }
      }
      final available=box.maxHeight-measure.height-14;
      measure.dispose();
      final time=Semantics(label:label,excludeSemantics:true,child:FittedBox(
        fit:BoxFit.scaleDown,child:DecoratedBox(
          decoration:BoxDecoration(color:Colors.black87,borderRadius:BorderRadius.circular(8)),
          child:Padding(padding:const EdgeInsets.symmetric(horizontal:10,vertical:5),
            child:Text(shown,maxLines:1,style:style)))));
      if (board==null || frame==null || available<24 || box.maxWidth<110) return time;
      final ratio=board.width/board.height;
      final height=math.min(math.min(92.0,available),math.min(165.0,box.maxWidth)/ratio);
      final width=height*ratio;
      return Column(mainAxisSize:MainAxisSize.min,children:[
        if (board.readSheet!=null)
          _SeekThumbnail(board,frame,Size(width,height),key:ObjectKey(board)),
        Flexible(child:time),
      ]);
    });
  }
}

/// One public sprite at a time. A sheet may be shorter or narrower than
/// its declared capacity. Its missing cells never change the time index.
class _SeekThumbnail extends StatefulWidget {
  const _SeekThumbnail(this.board,this.frame,this.size,{super.key});
  final FrameIndex board;
  final ({Uri url,int row,int column,int time}) frame;
  final Size size;
  @override
  State<_SeekThumbnail> createState()=>_SeekThumbnailState();
}

class _SeekThumbnailState extends State<_SeekThumbnail> {
  ui.Image? _image;
  Uri? _shown;
  int _columns=0,_rows=0;
  bool _busy=false;
  Timer? _settle;
  Uri get _target=>widget.frame.url;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(_SeekThumbnail old) {
    super.didUpdateWidget(old);
    if (old.frame.url!=_target) _schedule();
  }

  void _schedule() {
    _settle?.cancel();
    if (_busy || _shown==_target) return;
    // Fast drags can cross dozens of sheets in a single second. Skip the
    // intermediate requests, including those queued behind a slow download.
    _settle=Timer(const Duration(milliseconds:48),()=>unawaited(_read()));
  }

  Future<void> _read() async {
    if (!mounted || _busy || _shown==_target) return;
    final target=_target,board=widget.board;
    bool current()=>mounted && identical(widget.board,board) && _target==target;
    _busy=true;
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? info;
    ui.Codec? codec;
    ui.Image? image;
    try {
      final data=await board.readSheet!(target).timeout(const Duration(seconds:6));
      if (!current() || data.isEmpty || data.length>8388608) return;
      buffer=await ui.ImmutableBuffer.fromUint8List(data);
      if (!current()) return;
      info=await ui.ImageDescriptor.encoded(buffer);
      final w=info.width,h=info.height;
      if (!current() || w<board.width || h<board.height ||
          w>board.width*board.columns || h>board.height*board.rows ||
          w%board.width!=0 || h%board.height!=0 || w*h>16777216) return;
      final columns=w~/board.width,rows=h~/board.height;
      final scale=math.min(1.0,2048/math.max(w,h));
      // Decode to whole cells so a sample never borrows a neighbour's
      // pixels. Calculate the grid before downsampling, not from the cap.
      final cellWidth=math.max(1,(board.width*scale).floor());
      final cellHeight=math.max(1,(board.height*scale).floor());
      codec=await info.instantiateCodec(targetWidth:columns*cellWidth,targetHeight:rows*cellHeight);
      if (!current() || codec.frameCount!=1) return;
      image=(await codec.getNextFrame()).image;
      if (!current() || image.width!=columns*cellWidth || image.height!=rows*cellHeight) return;
      final old=_image;
      setState(() {
        _image=image;
        _shown=target;
        _columns=columns;
        _rows=rows;
      });
      image=null;
      old?.dispose();
    } catch (_) {
      // Optional preview failures never interrupt playback or commit a seek.
    } finally {
      image?.dispose();
      codec?.dispose();
      info?.dispose();
      buffer?.dispose();
      _busy=false;
      if (mounted && target!=_target) _schedule();
    }
  }

  @override
  void dispose() {
    _settle?.cancel();
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final frame=widget.frame,image=_image;
    if (image==null || frame.url!=_shown || frame.column>=_columns || frame.row>=_rows) {
      return const SizedBox.shrink();
    }
    final w=image.width~/_columns,h=image.height~/_rows;
    final cell=Rect.fromLTWH((frame.column*w).toDouble(),(frame.row*h).toDouble(),w.toDouble(),h.toDouble());
    return Padding(padding:const EdgeInsets.only(bottom:4),
      child:ClipRRect(borderRadius:BorderRadius.circular(9),
        child:CustomPaint(size:widget.size,painter:_ReplayCellPainter(image,cell))));
  }
}

class _ReplayCellPainter extends CustomPainter {
  const _ReplayCellPainter(this.image,this.cell);
  final ui.Image image;
  final Rect cell;
  @override
  void paint(Canvas canvas,Size size) {
    canvas.drawImageRect(image,cell,Offset.zero&size,Paint()..filterQuality=FilterQuality.none);
  }
  @override
  bool shouldRepaint(_ReplayCellPainter old)=>image!=old.image || cell!=old.cell;
}
