part of '../astra_presentation.dart';

enum _SurfaceDrag { undecided,zoom,pan,seek,switchRoom,panel,light,sound,ignore }

class _VideoInput {
  _VideoInput(this.owner);
  final _Playing owner;
  ScreenControls? get screen=>owner.widget.s.screen;
  final lens=ValueNotifier<(double,Offset)>((1,Offset.zero));
  final feedback=ValueNotifier<String>('');
  Timer? clear;
  Size size=Size.zero;
  double scale=1;
  Offset delta=Offset.zero,begin=Offset.zero;
  int gesture=0;
  bool capturing=false,disposed=false;
  _SurfaceDrag drag=_SurfaceDrag.undecided;
  double? startLevel;
  double movement=0;
  double? latest;
  bool sending=false;
  int? _writeFrame;
  (int,Offset)? _down;
  void releasePointer(PointerEvent event) {
    if (_down?.$1==event.pointer) _down=null;
    if (event is PointerCancelEvent) {
      gesture++;
      latest=null;
      if (drag==_SurfaceDrag.seek) owner.timeline.currentState?.cancel();
      drag=_SurfaceDrag.ignore;
    }
  }
  Offset? _edgeOrigin;
  bool _edgeReady=false;
  void cancelEdge() {
    _edgeOrigin=null;
    _edgeReady=false;
  }
  void edgeDown(PointerDownEvent event,int contacts) {
    cancelEdge();
    _down=contacts==1 ? (event.pointer,event.localPosition) : null;
    if(contacts!=1 || disposed || size.isEmpty || lens.value.$1>1.01 || !owner._edgePick) return;
    final media=MediaQuery.of(owner.context);
    final right=size.width-math.max(media.systemGestureInsets.right,media.padding.right);
    final dx=event.localPosition.dx;
    if(dx>=right-56 && dx<=right) _edgeOrigin=event.localPosition;
  }

  void resetLens() {
    scale=1;
    delta=Offset.zero;
    lens.value=(1,Offset.zero);
  }
  void reset({bool brightness=false}) {
    cancelEdge();
    _down=null;
    final write=_writeFrame;
    if (write!=null) WidgetsBinding.instance.cancelFrameCallbackWithId(write);
    _writeFrame=null;
    gesture++;
    latest=null;
    drag=_SurfaceDrag.ignore;
    clear?.cancel();
    if (!disposed) {
      resetLens();
      feedback.value='';
    }
    if (brightness) unawaited(screen?.reset());
  }
  void dispose(){
    reset(brightness:true);
    disposed=true;
    lens.dispose();
    feedback.dispose();
  }
  void _tell(String value){
    if (disposed) return;
    feedback.value=value;
    clear?.cancel();
    clear=Timer(const Duration(milliseconds:1200),(){
      if (!disposed) feedback.value='';
    });
  }
  void start(ScaleStartDetails info) {
    if (disposed || owner.locked || owner.floating) return;
    gesture++;
    startLevel=null;
    latest=null;
    movement=0;
    drag=_SurfaceDrag.undecided;
    // Gesture arena acceptance occurs after the first few pixels of movement.
    begin=info.pointerCount==1 ? _down?.$2 ?? info.localFocalPoint : info.localFocalPoint;
    scale=lens.value.$1;
    delta=lens.value.$2;
    owner._dropPress();
    owner._hide?.cancel();
  }
  void change(ScaleUpdateDetails info) {
    if (disposed || owner.locked || owner.floating || size.isEmpty || drag==_SurfaceDrag.ignore && info.pointerCount<2) return;
    final position=info.localFocalPoint;
    final shift=position-begin;
    if (info.pointerCount>1 && drag!=_SurfaceDrag.zoom) {
      if (drag==_SurfaceDrag.seek) owner.timeline.currentState?.cancel();
      gesture++;
      latest=null;
      cancelEdge();
      drag=_SurfaceDrag.zoom;
      begin=position;
      scale=lens.value.$1;
      delta=lens.value.$2;
      final output=owner.session.active;
      if (output is DirectVideoOutput) unawaited(output.useTexture().catchError((Object _){
        if (!disposed) { resetLens();_tell('当前输出不支持缩放'); }
      }));
    }
    if (drag==_SurfaceDrag.undecided) {
      if (shift.distance<6) return;
      final dx=shift.dx.abs(),dy=shift.dy.abs();
      if (scale>1.01) {
        drag=_SurfaceDrag.pan;
      } else if (dx>dy*1.35) {
        if(_edgeOrigin!=null && shift.dx<0) {
          drag=_SurfaceDrag.panel;
        } else {
          if (!owner.seekable) {drag=_SurfaceDrag.ignore;return;}
          drag=_SurfaceDrag.seek;
          owner._reveal();
          owner.timeline.currentState?.start();
        }
      } else if (dy>dx*1.35 && owner._swipeRooms &&
          begin.dx>size.width/3 && begin.dx<size.width*2/3) {
        drag=_SurfaceDrag.switchRoom;
      } else if (dy>dx*1.35 && screen!=null) {
        drag=begin.dx<size.width/2?_SurfaceDrag.light:_SurfaceDrag.sound;
        unawaited(_initial(gesture,drag));
      } else if (shift.distance>=30) {
        drag=_SurfaceDrag.ignore;
      }
    }
    switch(drag) {
      case _SurfaceDrag.zoom:
      case _SurfaceDrag.pan:
        final zoom=drag==_SurfaceDrag.zoom?(scale*info.scale).clamp(1.0,5.0).toDouble():scale;
        final pivot=begin-size.center(Offset.zero);
        final requested=position-begin+pivot+(delta-pivot)*(zoom/scale);
        final x=(zoom-1)*size.width/2,y=(zoom-1)*size.height/2;
        lens.value=(zoom,Offset(requested.dx.clamp(-x,x).toDouble(),requested.dy.clamp(-y,y).toDouble()));
        _tell((zoom*100).round().toString()+'%');
      case _SurfaceDrag.panel:
        final origin=_edgeOrigin;
        if(origin==null) return;
        final offset=position-origin;
        _edgeReady=offset.dx<=-56 && offset.dy.abs()<=-offset.dx*.65;
      case _SurfaceDrag.switchRoom:
        movement=-shift.dy/size.height;
        if (movement.abs()>.15) _tell(movement>0?'松开切换下一间':'松开切换上一间');
      case _SurfaceDrag.seek:
        owner.timeline.currentState?.slide(info.focalPointDelta.dx);
      case _SurfaceDrag.light:
      case _SurfaceDrag.sound:
        movement=-shift.dy/math.max(100.0,size.height*.83);
        _submit();
      case _SurfaceDrag.undecided:
      case _SurfaceDrag.ignore:
        break;
    }
  }
  void finish(ScaleEndDetails info) {
    final open=drag==_SurfaceDrag.panel && _edgeReady && !disposed && owner._edgePick;
    cancelEdge();
    if (drag==_SurfaceDrag.seek) owner.timeline.currentState?.finish();
    if(open) unawaited(owner._switchPanel());
    if (drag==_SurfaceDrag.switchRoom && movement.abs()>.15) owner._moveRoom(movement>0);
    if (lens.value.$1<1.02) resetLens();
    owner._armHide();
  }
  Future<void> _initial(int id,_SurfaceDrag type) async {
    final v=type==_SurfaceDrag.light?await screen?.brightness():await screen?.volume();
    if (id!=gesture || disposed || !owner._front || owner.floating) return;
    if (v==null) {drag=_SurfaceDrag.ignore;_tell('当前系统不支持调整');return;}
    startLevel=v;
    _submit();
  }
  void _submit() {
    if (startLevel==null || !owner._front || disposed) return;
    latest=(startLevel!+movement).clamp(drag==_SurfaceDrag.light ? .02 : 0.0,1.0).toDouble();
    _queueWrite();
  }

  void _queueWrite() {
    if (sending || _writeFrame!=null || disposed || latest==null || !owner._front) return;
    _writeFrame=WidgetsBinding.instance.scheduleFrameCallback((_) {
      _writeFrame=null;
      if (!disposed && owner._front && !owner.floating && !owner.locked && latest!=null) {
        unawaited(_send());
      }
    });
  }

  Future<void> _send() async {
    sending=true;
    try {
      final id=gesture;
      final v=latest!;
      latest=null;
      final light=drag==_SurfaceDrag.light;
      final actual=light?await screen?.brightness(v):await screen?.volume(v);
      if (id!=gesture || disposed || !owner._front || owner.floating) return;
      if (actual==null) { _tell('当前系统不支持调整');latest=null;return;}
      _tell((light?'亮度  ':'音量  ')+(actual*100).round().toString()+'%');
    } finally {
      sending=false;
      _queueWrite();
    }
  }

  Widget transform(Widget child)=>LayoutBuilder(builder:(_,bounds){
    size=bounds.biggest;
    return ClipRect(child:ValueListenableBuilder<(double,Offset)>(valueListenable:lens,child:child,
      builder:(_,state,video){
        final (factor,off)=state;
        final limitX=(factor-1)*size.width/2,limitY=(factor-1)*size.height/2;
        return Transform.translate(offset:Offset(off.dx.clamp(-limitX,limitX).toDouble(),
          off.dy.clamp(-limitY,limitY).toDouble()),
          child:Transform.scale(scale:factor,child:video));
      }));
  });

  Widget indicator(bool desktop)=>IgnorePointer(child:ValueListenableBuilder<String>(
    valueListenable:feedback,builder:(_,value,_) {
      if (value.isEmpty) return const SizedBox.shrink();
      return Align(alignment:desktop?Alignment.bottomLeft:Alignment.center,
        child:Padding(padding:desktop?const EdgeInsets.only(left:16,bottom:65):EdgeInsets.zero,
          child:DecoratedBox(decoration:BoxDecoration(color:Colors.black87,borderRadius:BorderRadius.circular(14)),
            child:Padding(padding:const EdgeInsets.symmetric(horizontal:14,vertical:8),
              child:Text(value,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Colors.white,
                fontSize:14,fontWeight:FontWeight.w600,fontFeatures:[FontFeature.tabularFigures()]))))));
    }));

  Future<void> frame({bool Function()? authorized}) async {
    if (capturing || disposed || authorized?.call()==false) return;
    final decoder=owner.session.active;
    if (decoder is! VideoFrameReader) { _tell('当前播放器暂无可截图画面');return; }
    final source=owner.room.id;
    capturing=true;
    try {
      final data=await decoder.frame().timeout(const Duration(seconds:8));
      if (disposed || !owner.mounted || owner.room.id!=source || owner.session.active!=decoder ||
          authorized?.call()==false) return;
      if(data==null || data.length<24 || ByteData.sublistView(data).getUint32(0)!=0x89504e47) {
        _tell('当前帧未就绪，请稍后再试');
        return;
      }
      if (await owner.widget.s.saveFrame(data) && !disposed) _tell('视频帧已保存');
    } catch (_) {
      if (!disposed && owner.session.active==decoder) _tell('截图未保存，请检查输出和存储空间');
    } finally {
      capturing=false;
    }
  }
}

extension _RoomHardware on _Playing {
  void _changeGain(double value) {
    if (!mounted || locked || leaving) return;
    _setFader(value);
    queueVolume();
    _indicateSound();
  }
  void _wheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.scrollDelta.dy==0 || widget.s.desktop==null ||
        locked || floating || ModalRoute.of(context)?.isCurrent!=true) return;
    _changeGain((muted?0.0:volume)+(event.scrollDelta.dy<0?5:-5));
  }
}
