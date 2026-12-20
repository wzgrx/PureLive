part of '../astra_presentation.dart';

enum _SurfaceDrag { undecided,zoom,pan,seek,switchRoom,restoreChat,panel,light,sound,ignore }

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
  final takingFrame=ValueNotifier<bool>(false);
  bool get capturing=>takingFrame.value;
  bool disposed=false;
  _SurfaceDrag drag=_SurfaceDrag.undecided;
  double? startLevel;
  double movement=0;
  double? latest;
  bool sending=false;
  int? _writeFrame;
  (int,Offset)? _down;
  bool _seekOrigin=true;
  // A scale recognizer can end one drag, start another and then restart
  // one-finger movement before all contacts have left the glass.
  bool _multi=false,_blocked=false;
  (double,Offset)? _beforeLens;
  int _textureRequest=0;
  bool get _available=>!disposed && owner.mounted && owner._front && !owner.locked &&
      !owner.floating && !owner.leaving;
  bool get suppressTap=>_multi || _blocked;


  // The route's system-gesture bands are in screen coordinates. Keep the
  // checks local to seeking: vertical volume, zoom and room tools still work.
  bool _insideSeekArea(PointerDownEvent event) {
    if (event.kind!=ui.PointerDeviceKind.touch) return true;
    final media=MediaQuery.of(owner.context);
    final safe=media.padding,edge=media.systemGestureInsets;
    final p=event.position;
    return p.dx>=math.max(24.0,math.max(safe.left,edge.left)) &&
        p.dx<=media.size.width-math.max(24.0,math.max(safe.right,edge.right)) &&
        p.dy>=math.max(safe.top,edge.top) &&
        p.dy<=media.size.height-math.max(safe.bottom,edge.bottom);
  }

  void _abortSeek() {
    _seekOrigin=false;
    if (drag!=_SurfaceDrag.seek) return;
    drag=_SurfaceDrag.ignore;
    owner.timeline.currentState?.cancelPicture();
  }
  VideoSystemEdge _edge=VideoSystemEdge.none;
  bool _updated=false,_acknowledged=false;
  bool _traceGesture=false;
  void _trace(SystemEvent phase) {
    if (!_traceGesture || disposed || !owner.mounted) return;
    owner.widget.s.library.recordEvent(phase);
  }

  void releasePointer(PointerEvent event) {
    if (_down?.$1==event.pointer) _down=null;
    if (event is PointerCancelEvent) {
      _abortSeek();
      cancelDrag();
      if (!disposed && owner.mounted && !owner.leaving) owner._armHide();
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
    // ScaleGestureRecognizer may end its one-finger gesture before the
    // first two-finger update. Retire its preview at raw pointer-down.
    if (contacts==1) {
      _multi=false;
      _blocked=false;
    } else {
      final interrupted=_blocked || _multi || contacts!=2;
      _multi=true;
      _abortSeek();
      // Drop pending brightness/volume writes, room swipes and panel actions
      // before Flutter sends onScaleEnd for the former single-pointer drag.
      cancelDrag();
      _blocked=interrupted;
    }
    _seekOrigin=contacts==1 && !disposed && owner.mounted && _insideSeekArea(event);
    _down=contacts==1 ? (event.pointer,event.localPosition) : null;
    _edge=VideoSystemEdge.none;
    _traceGesture=false;
    if (contacts==1 && !disposed && owner.mounted && !owner.floating && !owner.locked && !owner.leaving) {
      _edge=VideoSystemEdge.at(owner.context,event.position.dy,event.kind);
      final host=owner.widget.s;
      _traceGesture=host.operatingSystem=='ios' &&
          host.library.preference('enableLocalLog')==true &&
          ReportLevel.read(host.library.preference('logLevel'))==ReportLevel.debug;
      _trace(SystemEvent.gestureDown);
    }
    if(contacts!=1 || disposed || size.isEmpty || lens.value.$1>1.01 || !owner._edgePick) return;
    final media=MediaQuery.of(owner.context);
    final right=size.width-math.max(media.systemGestureInsets.right,media.padding.right);
    final dx=event.localPosition.dx;
    if(dx>=right-56 && dx<=right) _edgeOrigin=event.localPosition;
  }

  void resetLens() {
    if (disposed) return;
    _textureRequest++;
    _beforeLens=null;
    if (drag==_SurfaceDrag.zoom || drag==_SurfaceDrag.pan) cancelDrag();
    scale=1;
    delta=Offset.zero;
    lens.value=(1,Offset.zero);
  }
  void cancelDrag() {
    _blocked=true;
    final before=_beforeLens;
    _beforeLens=null;
    if (before!=null && !disposed) {
      _textureRequest++;
      lens.value=before;
    }
    if (_updated && !_acknowledged) _trace(SystemEvent.gestureCancel);
    _updated=false;
    _acknowledged=false;
    startLevel=null;
    movement=0;
    cancelEdge();
    _down=null;
    _edge=VideoSystemEdge.none;
    _traceGesture=false;
    final write=_writeFrame;
    if (write!=null) WidgetsBinding.instance.cancelFrameCallbackWithId(write);
    _writeFrame=null;
    gesture++;
    latest=null;
    drag=_SurfaceDrag.ignore;
    clear?.cancel();
    if (!disposed) feedback.value='';
  }
  void background() {
    reset();
    final device=screen;
    if(device is SceneBrightness && !owner.floating && !owner._inApp && !owner.leaving) {
      unawaited((device as SceneBrightness).suspendBrightness());
    } else {
      unawaited(device?.reset());
    }
  }
  void foreground() {
    if (disposed || !owner.mounted || owner.leaving || owner.widget.s.operatingSystem!='ios') return;
    final device=screen;
    if(device is! SceneBrightness) return;
    if(owner.floating || owner._inApp || !owner._rotationVisible) {
      unawaited(screen?.reset());
      return;
    }
    unawaited((device as SceneBrightness).resumeBrightness());
  }
  void reset({bool brightness=false}) {
    cancelDrag();
    if (!disposed) resetLens();
    if (brightness) unawaited(screen?.reset());
  }
  void dispose(){
    reset(brightness:true);
    disposed=true;
    lens.dispose();
    takingFrame.dispose();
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
    if (!_available || _blocked || _multi && info.pointerCount!=2 ||
        !info.localFocalPoint.isFinite) return;
    gesture++;
    _updated=false;
    _acknowledged=false;
    _trace(SystemEvent.gestureStart);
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
    if (!_available || size.isEmpty || !size.isFinite || _blocked ||
        _multi && info.pointerCount!=2 || drag==_SurfaceDrag.ignore && info.pointerCount<2) return;
    final position=info.localFocalPoint;
    if (!position.isFinite || !info.scale.isFinite || info.scale<=0 || info.pointerCount>2) {
      _abortSeek();
      cancelDrag();
      return;
    }
    final shift=position-begin;
    if (info.pointerCount>1 && drag!=_SurfaceDrag.zoom) {
      _abortSeek();
      gesture++;
      latest=null;
      cancelEdge();
      _beforeLens=lens.value;
      drag=_SurfaceDrag.zoom;
      begin=position;
      scale=lens.value.$1;
      delta=lens.value.$2;
      final output=owner.session.active;
      final request=++_textureRequest;
      if (output is DirectVideoOutput) unawaited(output.useTexture().catchError((Object _) {
        if (!_available || request!=_textureRequest || !identical(output,owner.session.active)) return;
        resetLens();
        _tell(ClientWords.of(owner.context,'当前输出不支持缩放'));
      }));
    }
    if (drag==_SurfaceDrag.undecided) {
      final axis=VideoSwipeAxis.decide(shift);
      if (axis==VideoSwipeAxis.pending && (scale<=1.01 || shift.distanceSquared<36)) return;
      final center=begin.dx>size.width/3 && begin.dx<size.width*2/3;
      if (scale>1.01) {
        _beforeLens=lens.value;
        drag=_SurfaceDrag.pan;
      } else if (axis==VideoSwipeAxis.horizontal) {
        _trace(SystemEvent.gestureHorizontal);
        if(_edgeOrigin!=null && shift.dx<0) {
          drag=_SurfaceDrag.panel;
        } else {
          if (!owner.seekable || !_seekOrigin ||
              owner.timeline.currentState?.start(ReplayInput.picture)!=true) {
            drag=_SurfaceDrag.ignore;
            return;
          }
          drag=_SurfaceDrag.seek;
          owner._reveal();
        }
      } else if (axis!=VideoSwipeAxis.vertical) {
        drag=_SurfaceDrag.ignore;
      } else if (center && shift.dy<0 && owner._mayRestoreChat &&
          !owner._swipeRooms && _edge!=VideoSystemEdge.top) {
        _trace(SystemEvent.gesturePanel);
        drag=_SurfaceDrag.restoreChat;
      } else if (_edge!=VideoSystemEdge.none) {
        _trace(SystemEvent.gestureEdge);
        drag=_SurfaceDrag.ignore;
      } else if (center && owner._swipeRooms) {
        drag=_SurfaceDrag.switchRoom;
      } else if (screen!=null) {
        drag=begin.dx<size.width/2?_SurfaceDrag.light:_SurfaceDrag.sound;
        _trace(drag==_SurfaceDrag.light?SystemEvent.gestureBrightness:SystemEvent.gestureVolume);
        unawaited(_initial(gesture,drag));
      } else {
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
      case _SurfaceDrag.restoreChat:
        movement=-shift.dy;
        if (movement>64) _tell(ClientWords.of(owner.context,'松开恢复弹幕栏'));
      case _SurfaceDrag.switchRoom:
        movement=-shift.dy/size.height;
        if (movement.abs()>.15) _tell(ClientWords.of(owner.context,movement>0?'松开切换下一间':'松开切换上一间'));
      case _SurfaceDrag.seek:
        final timeline=owner.timeline.currentState;
        if (timeline==null || !timeline.pictureActive) {
          drag=_SurfaceDrag.ignore;
        } else if (shift.dy <= -(size.height*.16).clamp(36.0,76.0)) {
          _abortSeek();
          _tell(ClientWords.of(owner.context,'已取消定位'));
        } else {
          timeline.slide(shift.dx,size.width);
        }
      case _SurfaceDrag.light:
      case _SurfaceDrag.sound:
        if (!_updated) {
          _updated=true;
          _trace(SystemEvent.gestureUpdate);
        }
        movement=-shift.dy/math.max(100.0,size.height*.83);
        _submit();
      case _SurfaceDrag.undecided:
      case _SurfaceDrag.ignore:
        break;
    }
  }
  void finish(ScaleEndDetails info) {
    if (disposed || !owner.mounted || owner.leaving) return;
    if (!_available || _blocked || _multi && drag!=_SurfaceDrag.zoom ||
        info.pointerCount>0 && drag!=_SurfaceDrag.zoom) {
      _abortSeek();
      if (!_multi && !_blocked) cancelDrag();
      if (owner._contacts.isEmpty) owner._armHide();
      return;
    }
    final open=drag==_SurfaceDrag.panel && _edgeReady && owner._edgePick;
    cancelEdge();
    if (drag==_SurfaceDrag.seek) {
      if (disposed || !owner.mounted || info.pointerCount>0 ||
          !_seekOrigin || !owner._front || owner.locked ||
          owner.floating || owner.leaving || ModalRoute.isCurrentOf(owner.context)!=true) {
        _abortSeek();
      } else {
        owner.timeline.currentState?.finish(ReplayInput.picture);
      }
      drag=_SurfaceDrag.ignore;
    }
    if(open) unawaited(owner._switchPanel());
    if (drag==_SurfaceDrag.restoreChat && movement>64 && !disposed) owner._restoreChat();
    if (drag==_SurfaceDrag.switchRoom && movement.abs()>.15) owner._moveRoom(movement>0);
    if (drag==_SurfaceDrag.zoom || drag==_SurfaceDrag.pan) {
      _beforeLens=null;
      drag=_SurfaceDrag.ignore;
      if (lens.value.$1<1.02) resetLens();
    }
    owner._armHide();
  }
  Future<void> _initial(int id,_SurfaceDrag type) async {
    final v=type==_SurfaceDrag.light?await screen?.brightness():await screen?.volume();
    if (id!=gesture || disposed || !owner._front || owner.floating ||
        owner.locked || owner.leaving || type!=drag) return;
    if (v==null || !v.isFinite) {
      _trace(SystemEvent.gestureReadFailed);
      drag=_SurfaceDrag.ignore;
      _tell(ClientWords.of(owner.context,'当前系统不支持调整'));
      return;
    }
    _trace(SystemEvent.gestureBaseline);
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
      if (!disposed && owner._front && !owner.floating && !owner.locked && !owner.leaving && latest!=null) {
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
      if (id!=gesture || disposed || !owner._front || owner.floating ||
          owner.locked || owner.leaving) return;
      if (actual==null || !actual.isFinite) {
        _trace(SystemEvent.gestureWriteFailed);
        drag=_SurfaceDrag.ignore;
        _tell(ClientWords.of(owner.context,'当前系统不支持调整'));
        latest=null;
        return;
      }
      if (!_acknowledged) {
        _acknowledged=true;
        _trace(SystemEvent.gestureApplied);
      }
      _tell(ClientWords.of(owner.context,light?'亮度':'音量')+'  '+(actual*100).round().toString()+'%');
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
    takingFrame.value=true;
    try {
      final data=await decoder.frame().timeout(const Duration(seconds:8));
      if (disposed || !owner.mounted || owner.room.id!=source || owner.session.active!=decoder ||
          authorized?.call()==false) return;
      if(data==null || data.length<24 || ByteData.sublistView(data).getUint32(0)!=0x89504e47) {
        _tell('当前帧未就绪，请稍后再试');
        return;
      }
      if (authorized==null) {
        final dimensions=ByteData.sublistView(data);
        final w=dimensions.getUint32(16),h=dimensions.getUint32(20);
        if(w==0 || h==0 || w*h>33554432 || w>16384 || h>16384) {
          _tell('当前帧尺寸异常，请切换画质后重试');return;
        }
        bool current()=>!disposed && owner.mounted && owner.room.id==source &&
            owner.session.active==decoder && !owner.floating && !owner.leaving;
        final overlay=await _pictureOverlay(owner._pictureComments,w,h);
        if (!current()) {overlay?.dispose();return;}
        try {
          await showDialog<void>(context:owner.context,builder:(_)=>_FramePreview(
            data,w,h,overlay,owner.widget.s,current));
        } finally {overlay?.dispose();}
        return;
      }
      final saved=await owner.widget.s.saveFrame(data);
      if (!disposed && owner.mounted && owner.room.id==source && owner.session.active==decoder) {
        _tell(saved?'视频帧已保存':'已取消保存视频帧');
      }
    } catch (_) {
      if (!disposed && owner.session.active==decoder) _tell('截图未保存，请检查输出和存储空间');
    } finally {
      if (!disposed) takingFrame.value=false;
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

/// Only the comment layer is rasterized. The media itself can use a native
/// surface and is always read from the player's frame-export API.
Future<ui.Image?> _pictureOverlay(GlobalKey key,int width,int height) async {
  if (key.currentContext==null) return null;
  try {
    await WidgetsBinding.instance.endOfFrame;
    final boundary=key.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary || !boundary.attached || !boundary.hasSize ||
        boundary.size.isEmpty) return null;
    final scale=math.min(width/boundary.size.width,height/boundary.size.height).clamp(.1,3.0).toDouble();
    return await boundary.toImage(pixelRatio:scale);
  } catch (_) {return null;}
}

Future<Uint8List> _withComments(Uint8List bytes,ui.Image overlay,int width,int height) async {
  final codec=await ui.instantiateImageCodec(bytes);
  try {
    final image=(await codec.getNextFrame()).image;
    try {
      final recorder=ui.PictureRecorder();
      final canvas=ui.Canvas(recorder);
      canvas.drawImage(image,Offset.zero,ui.Paint());
      final source=Size(overlay.width.toDouble(),overlay.height.toDouble());
      final target=Size(width.toDouble(),height.toDouble());
      final fitted=applyBoxFit(BoxFit.contain,source,target);
      canvas.drawImageRect(overlay,Offset.zero&source,
        Alignment.center.inscribe(fitted.destination,Offset.zero&target),ui.Paint()..filterQuality=FilterQuality.medium);
      final picture=recorder.endRecording();
      try {
        final composite=await picture.toImage(width,height);
        try {
          final output=await composite.toByteData(format:ui.ImageByteFormat.png);
          if (output==null) throw const FormatException();
          return output.buffer.asUint8List(output.offsetInBytes,output.lengthInBytes);
        } finally {composite.dispose();}
      } finally {picture.dispose();}
    } finally {image.dispose();}
  } finally {codec.dispose();}
}

class _FramePreview extends StatefulWidget {
  const _FramePreview(this.original,this.width,this.height,this.comments,this.s,this.current);
  final Uint8List original;
  final int width,height;
  final ui.Image? comments;
  final Services s;
  final bool Function() current;
  @override State<_FramePreview> createState()=>_FramePreviewState();
}

class _FramePreviewState extends State<_FramePreview> {
  Uint8List? combined;
  bool include=false,busy=false;
  String? message;
  bool get share=>!widget.s.televisionLayout && const {'android','ios'}.contains(widget.s.operatingSystem);
  Uint8List get image=>include?combined!:widget.original;

  Future<void> _switch(bool next) async {
    if (busy || next==include) return;
    if (!next || combined!=null) {setState((){include=next;message=null;});return;}
    final overlay=widget.comments;
    if (overlay==null) return;
    final handle=overlay.clone();
    setState(()=>busy=true);
    try {
      final result=await _withComments(widget.original,handle,widget.width,widget.height);
      if (!mounted) return;
      setState((){combined=result;include=true;message=null;});
    } catch (_) {
      if (mounted) setState(()=>message='弹幕合成失败，已保留原始画面');
    } finally {
      handle.dispose();
      if(mounted) setState(()=>busy=false);
    }
  }

  Future<void> _export(bool sharing) async {
    if (busy || !widget.current()) {
      if (!busy) setState(()=>message='房间或线路已变化，请关闭后重新截取');
      return;
    }
    setState((){busy=true;message=null;});
    try {
      final data=image;
      final ok=sharing?await const MethodChannel('astra/host').invokeMethod<bool>('shareFrame',data)==true:
          await widget.s.saveFrame(data);
      if (!mounted) return;
      setState(()=>message=sharing?(ok?'已打开系统分享':'当前设备未打开系统分享'):
        ok?'已保存 PNG 截图':'已取消保存');
    } catch (_) {if(mounted) setState(()=>message=sharing?'系统分享未启动，请先保存图片':'未保存，请检查存储位置');}
    finally {if(mounted) setState(()=>busy=false);}
  }

  @override Widget build(BuildContext context)=>Dialog(child:ConstrainedBox(
    constraints:const BoxConstraints(maxWidth:740),child:SingleChildScrollView(
      padding:const EdgeInsets.all(16),child:Column(mainAxisSize:MainAxisSize.min,
        crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Row(children:[
            Expanded(child:Text('截图预览',style:Theme.of(context).textTheme.titleLarge)),
            IconButton(tooltip:'关闭',onPressed:()=>Navigator.pop(context),icon:const Icon(Icons.close)),
          ]),
          Wrap(spacing:8,children:[
            ChoiceChip(label:const Text('原始画面'),selected:!include,onSelected:busy?null:(_)=>_switch(false)),
            ChoiceChip(label:const Text('包含弹幕'),selected:include,
              onSelected:busy || widget.comments==null?null:(_)=>_switch(true)),
          ]),
          const SizedBox(height:8),
          ConstrainedBox(constraints:BoxConstraints(maxHeight:MediaQuery.sizeOf(context).height*.48),
            child:ColoredBox(color:Colors.black,child:Image.memory(image,cacheWidth:1280,
              fit:BoxFit.contain,gaplessPlayback:true,errorBuilder:(_,_,_)=>const Text('图片预览失败')))),
          const SizedBox(height:8),
          Text(widget.width.toString()+' × '+widget.height.toString()+' · PNG'+
              (include?' · 含当前画面弹幕':widget.comments==null?' · 当前无弹幕层':' · 仅视频原帧')),
          if(busy) const LinearProgressIndicator(),
          if(message!=null) Semantics(liveRegion:true,child:Text(message!)),
          OverflowBar(spacing:10,children:[
            if(share) OutlinedButton.icon(onPressed:busy?null:()=>_export(true),
              icon:const Icon(Icons.share_outlined),label:const AstraText('分享')),
            FilledButton.icon(autofocus:widget.s.televisionLayout,onPressed:busy?null:()=>_export(false),
              icon:const Icon(Icons.save_alt),label:const Text('保存图片')),
          ]),
        ]))));
}
