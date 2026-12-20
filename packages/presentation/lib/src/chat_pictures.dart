part of '../astra_presentation.dart';

/// Reuse the bounded HTTP client. Keep native bitmaps alive only while a list
/// row or an on-screen message needs them, never for the whole room history.
final _imagePools = Expando<_PicturePool>();
_PicturePool _poolFor(Covers covers) => _imagePools[covers] ??= _PicturePool(covers);

typedef _ClipKey = (Uri,String?,(int,int)?);

class _PicturePool {
  _PicturePool(this.covers);
  final Covers covers;
  final _live = <_ClipKey,_Clip>{};
  final _bundles = <String,Future<ByteData>>{};

  Future<ByteData> open(String file) {
    final hit = _bundles.remove(file);
    if (hit != null) return _bundles[file] = hit;
    if (_bundles.length >= 2) _bundles.remove(_bundles.keys.first);
    final pending = rootBundle.load(file);
    _bundles[file] = pending;
    unawaited(pending.then<void>((_) {},onError:(Object _) {
      if (identical(_bundles[file],pending)) _bundles.remove(file);
    }));
    return pending;
  }
  final _queue = <_Clip>[];
  int _workers = 0, _frames = 0, _bytes = 0;

  _Clip? acquire(ChatEmote e) => e.symbolOnly?null:_acquire((e.url,e.asset,e.range));
  _Clip? giftIcon(Uri? url) {
    if (url==null || url.scheme!='https' || url.host.isEmpty || url.userInfo.isNotEmpty) return null;
    return _acquire((url,null,null));
  }
  // SOOP's signature table is scoped to a presenter. A room-specific
  // image for such a code outranks the platform-wide pack.
  static bool _localFirst(_ClipKey key)=>key.$2!=null &&
      !(key.$2=='assets/chat/soop.pack' && key.$1.scheme=='https');

  _Clip? _acquire(_ClipKey key) {
    final old = _live[key];
    if (old != null) {
      old.users++;
      return old;
    }
    final local=_localFirst(key);
    if (_live.length >= 72 || _queue.length >= (local?48:32)) return null;
    final clip = _Clip(this,key);
    _live[key] = clip;
    if (local) {
      final remote=_queue.indexWhere((item)=>!_localFirst(item.key));
      _queue.insert(remote<0?_queue.length:remote,clip);
    } else {
      _queue.add(clip);
    }
    _schedule();
    return clip;
  }

  void _schedule() {
    while (_workers<3 && _queue.isNotEmpty) {
      // Don't strand local reactions behind two pending network requests.
      // This extra slot can never fall through to a network download.
      final index=_workers<2?0:_queue.indexWhere((item)=>item.key.$1.scheme=='asset');
      if (index<0) break;
      final item = _queue.removeAt(index);
      _workers++;
      unawaited(item.load().whenComplete(() {
        _workers--;
        _schedule();
      }));
    }
  }

  void drop(_Clip item) {
    _live.remove(item.key);
    item._inline?.dispose();
    if (_queue.remove(item)) item.finish();
    item.job?.release();
    item.job=null;
    for (final f in item.frames) {
      _bytes -= f.$1.width * f.$1.height * 4;
      _frames--;
      f.$1.dispose();
    }
    item.frames.clear();
  }
}

class _Clip {
  _Clip(this.owner,this.key);
  final _PicturePool owner;
  final _ClipKey key;
  final ready = Completer<void>();
  Completer<void>? _poster;

  // A full animation can take several frames to decode. The poster is
  // usable immediately, but never advance its clock until ready completes.
  Future<void> get poster {
    if (frames.isNotEmpty || ready.isCompleted) return Future<void>.value();
    return (_poster??=Completer<void>()).future;
  }
  void _signalPoster() {
    _poster?.complete();
    _poster=null;
  }
  void finish() {
    _signalPoster();
    ready.complete();
  }

  final frames = <(ui.Image,int)>[];
  int users = 1, duration = 0;
  CoverRequest? job;
  bool get alive => users > 0;
  void release() {
    if (--users == 0) owner.drop(this);
  }

  Future<void> _fromPack() async {
    final asset=key.$2;
    if (!alive || asset==null || !asset.startsWith('assets/') || asset.contains('..')) return;
    try {
      final bin=await owner.open(asset);
      final (start,size)=key.$3??(0,bin.lengthInBytes);
      if (alive && start>=0 && size>0 && size<=4194304 && start+size<=bin.lengthInBytes) {
        await _decode(Uint8List.sublistView(bin,start,start+size));
      }
    } catch (_) { /* A missing or incompatible pack leaves the URL available. */ }
  }

  Future<void> load() async {
    try {
      final local=_PicturePool._localFirst(key);
      if (local) await _fromPack();
      if (alive && frames.isEmpty && key.$1.scheme=='https') {
        try {
          final request=owner.covers.watch(key.$1);
          job=request;
          final bytes=await request.image.timeout(Duration(milliseconds:key.$2==null?3500:1250));
          if (alive && bytes!=null && bytes.isNotEmpty && bytes.length<=4194304) await _decode(bytes);
        } catch (_) {
          // A failed signature may still have an exact generic equivalent.
        } finally {
          job?.release();
          job=null;
        }
      }
      if (!local && frames.isEmpty) await _fromPack();
    } finally {
      job?.release();
      job=null;
      finish();
    }
  }

  Future<void> _decode(Uint8List data) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(data);
    ui.ImageDescriptor? info;
    ui.Codec? codec;
    var expected = 0;
    try {
      info = await ui.ImageDescriptor.encoded(buffer);
      final w = info.width, h = info.height;
      if (!alive || w < 1 || h < 1 || w > 4096 || h > 4096 || w*h > 4194304) return;
      final scale = math.min(1.0,math.min(256/w,96/h));
      final width = math.max(1,(w*scale).round()),height = math.max(1,(h*scale).round());
      codec = await info.instantiateCodec(targetWidth:width,targetHeight:height);
      expected = codec.frameCount;
      final count = expected > 120 ? 1 : expected;
      const limit = 24*1024*1024;
      // Reserve one maximum-sized poster per live slot. A burst of animated
      // gifts must not prevent subsequent static reactions from appearing.
      const posters=72;
      for (var i = 0; i < count && alive; i++) {
        final byteLimit=i==0?limit:limit-posters*256*96*4;
        if (owner._frames >= (i==0?320:320-posters) || owner._bytes + width*height*4 > byteLimit) break;
        // Account for both decoders even while getNextFrame is suspended.
        owner._frames++;
        owner._bytes += width*height*4;
        late final ui.FrameInfo next;
        try {
          next = await codec.getNextFrame();
        } finally {
          owner._bytes -= width*height*4;
          owner._frames--;
        }
        final image = next.image;
        final size = image.width*image.height*4;
        if (!alive || image.width > 256 || image.height > 96 || owner._bytes + size > byteLimit) {
          image.dispose();
          break;
        }
        owner._bytes += size;
        owner._frames++;
        duration += next.duration.inMilliseconds.clamp(24,10000);
        frames.add((image,duration));
        if (i==0) _signalPoster();
      }
    } finally {
      // A partially decoded animation must never loop the first few frames.
      // Keep its poster when the frame limit or the shared budget is reached.
      if (frames.length != expected && frames.length > 1) {
        while (frames.length > 1) {
          final image = frames.removeLast().$1;
          owner._bytes -= image.width*image.height*4;
          owner._frames--;
          image.dispose();
        }
        duration = frames.first.$2;
      }
      codec?.dispose();
      info?.dispose();
      buffer.dispose();
    }
  }

  _InlineClock? _inline;
  _InlineClock get inlineClock=>_inline??=_InlineClock(this);

  ui.Image? at(int milliseconds)=>frames.isEmpty?null:frames[indexAt(milliseconds)].$1;

  // Both overlay and transcript use exclusive cumulative frame ends.
  // Preserve the fractional millisecond so the alarm never drifts.
  int untilChangeUs(int elapsedUs,int index) =>
      frames[index].$2*1000-elapsedUs%(duration*1000);

  int indexAt(int milliseconds) {
    if (frames.length<=1 || !ready.isCompleted) return 0;
    final t = milliseconds % duration;
    int a = 0,b = frames.length-1;
    while (a < b) {
      final m = (a+b) ~/ 2;
      if (t < frames[m].$2) { b = m; } else { a = m+1; }
    }
    return a;
  }
}

class _ChatPicture extends StatefulWidget {
  const _ChatPicture(this.pool,this.picture,this.code,this.size,this.style);
  final _PicturePool pool;
  final ChatEmote picture;
  final String code;
  final double size;
  final TextStyle? style;
  @override
  State<_ChatPicture> createState() => _ChatPictureState();
}

// Render only an already recognised emote. Never rewrite literal chat,
// its original UTF-16 offsets, saved comments or accessibility labels.
String _pictureFallback(String code)=>switch (code) {
  '[赞]' || '[点赞]' || '[强]' || '[赞R]' || '[点赞R]'=>'👍',
  '[鼓掌]' || '[鼓掌R]'=>'👏','[爱心]'=>'❤️','[比心]'=>'🫶','[微笑]'=>'🙂',
  _=>code,
};

/// All transcript occurrences of one animation share a single frame timer.
/// The video layer uses its own media clock so pausing or seeking a replay
/// never advances a flight through this timer.
final class _InlineClock extends ChangeNotifier with WidgetsBindingObserver {
  _InlineClock(this.clip);
  final _Clip clip;
  final _time=Stopwatch();
  Timer? _alarm;
  bool _observing=false;
  int frame=0;

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    if (_observing) return;
    _observing=true;
    WidgetsBinding.instance.addObserver(this);
    _sync(WidgetsBinding.instance.lifecycleState);
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) _detach();
  }

  void _detach() {
    if (!_observing) return;
    _observing=false;
    WidgetsBinding.instance.removeObserver(this);
    _time.stop();
    _alarm?.cancel();
    _alarm=null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state)=>_sync(state);

  void _sync(AppLifecycleState? state) {
    if (!_observing) return;
    if (state==AppLifecycleState.hidden || state==AppLifecycleState.paused ||
        state==AppLifecycleState.detached) {
      _time.stop();
      _alarm?.cancel();
      _alarm=null;
      return;
    }
    if (_time.isRunning) return;
    _time.start();
    _step(notify:false);
  }

  void _step({bool notify=true}) {
    _alarm=null;
    if (!_observing || !_time.isRunning || !clip.alive || clip.frames.length<2) return;
    final now=_time.elapsedMicroseconds;
    final next=clip.indexAt(now~/1000);
    final changed=frame!=next;
    frame=next;
    _alarm=Timer(Duration(microseconds:clip.untilChangeUs(now,next)),_step);
    if (notify && changed) notifyListeners();
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }
}

final class _InlinePicture extends CustomPainter {
  _InlinePicture(this.clip,this.clock):super(repaint:clock);
  final _Clip clip;
  final _InlineClock? clock;

  @override
  void paint(Canvas canvas,Size size) {
    if (!clip.alive || clip.frames.isEmpty || size.isEmpty) return;
    paintImage(canvas:canvas,rect:Offset.zero & size,
        image:clip.frames[clock?.frame??0].$1,fit:BoxFit.contain);
  }

  @override
  bool shouldRepaint(_InlinePicture old)=>!identical(old.clip,clip) || !identical(old.clock,clock);
}

class _ChatPictureState extends State<_ChatPicture> {
  _Clip? _clip;

  @override
  void initState() {
    super.initState();
    _watch();
  }
  void _watch() {
    final clip = widget.pool.acquire(widget.picture);
    _clip = clip;
    if (clip==null || clip.ready.isCompleted) return;
    unawaited(clip.poster.then<void>((_) {
      if (mounted && identical(clip,_clip) && clip.frames.isNotEmpty && !clip.ready.isCompleted) {
        setState(() {});
      }
    }));
    unawaited(clip.ready.future.then<void>((_) {
      if (!mounted || !identical(clip,_clip)) return;
      setState(() {});
    }));
  }
  @override
  void didUpdateWidget(_ChatPicture old) {
    super.didUpdateWidget(old);
    if (old.picture.url != widget.picture.url || old.picture.asset != widget.picture.asset ||
        old.picture.range != widget.picture.range || old.pool != widget.pool) {
      _clip?.release();
      _watch();
    }
  }
  @override
  Widget build(BuildContext context) {
    final clip = _clip;
    final size = MediaQuery.textScalerOf(context).scale(widget.size);
    if (clip==null || clip.frames.isEmpty) {
      final label=_pictureFallback(widget.code);
      final value=Text(label,semanticsLabel:widget.code,style:widget.style,maxLines:1,overflow:TextOverflow.ellipsis);
      // Keep a recognized emoji in the same square as its eventual bitmap.
      // Unknown codes retain their full readable label.
      return label==widget.code?value:SizedBox.square(dimension:size,
        child:FittedBox(fit:BoxFit.scaleDown,child:value));
    }
    final animate=clip.ready.isCompleted && clip.frames.length>1 &&
        !MediaQuery.disableAnimationsOf(context) && TickerMode.valuesOf(context).enabled;
    return Semantics(label:widget.code,image:true,child:RepaintBoundary(
      child:CustomPaint(size:Size.square(size),painter:_InlinePicture(clip,animate?clip.inlineClock:null))));
  }
  @override
  void dispose() {
    _clip?.release();
    super.dispose();
  }
}

/// Keep the event intact for filtering, moderation, replay and XML. This is
/// presentation-only. Never move offsets inside an emote-addressed payload.
String _giftSentence(BuildContext context,ChatEvent event,String text,String? streamer,bool names) {
  if (event.emotes.isNotEmpty || !text.startsWith('送出 ')) return text;
  final receiver=event.gift?.receiver.trim()??'';
  final addressed=names && receiver.isNotEmpty && receiver!=streamer?.trim() &&
      receiver.length<=512 && !RegExp(r'[\x00-\x1f\x7f]').hasMatch(receiver);
  final verb=addressed?ClientWords.of(context,'送给 {name}',args:{'name':receiver}):
      ClientWords.of(context,'送出');
  return verb+' '+text.substring('送出 '.length).trimLeft();
}

String? _chatPresentationText(BuildContext context,ChatEvent event,Room room,bool names) {
  if (event.interfaceNotice && event.kind==ChatKind.system) return ClientWords.of(context,event.text);
  if (event.kind==ChatKind.gift) return _giftSentence(context,event,event.text,room.name,names);
  return null;
}

TextSpan _chatContent(ChatEvent event,Covers covers,{required bool textOnly,
    TextStyle? style,double size = 18,String? giftText}) {
  if (textOnly || event.emotes.isEmpty) return TextSpan(text:giftText??event.text,style:style);
  final parts = <InlineSpan>[];
  var from = 0;
  for (final p in event.pictures) {
    if (p.start > from) parts.add(TextSpan(text:event.text.substring(from,p.start)));
    parts.add(WidgetSpan(alignment:PlaceholderAlignment.middle,
      child:_ChatPicture(_poolFor(covers),p,event.text.substring(p.start,p.end),size,style)));
    from = p.end;
  }
  if (from < event.text.length) parts.add(TextSpan(text:event.text.substring(from)));
  return TextSpan(style:style,children:parts);
}

/// The lane scheduler needs immutable dimensions before any HTTP reply arrives.
/// Only the picture inside the slot changes. Its text fallback stays available.
class _FlightText {
  _FlightText(String prefix,String text,TextStyle style,ChatEvent event,
      _PicturePool pool,_FlightPrints prints,bool textOnly,this.opacity,this.motion) {
    // TextPainter reports the paragraph box, excluding stroke and shadow.
    // Reserve their extent before lane placement, including local style overrides.
    final slant=style.fontStyle==FontStyle.italic ? (style.fontSize??18)*.18 : 0.0;
    var reach=0.0;
    for (final shadow in style.shadows??const <Shadow>[]) {
      final extent=math.max(shadow.offset.dx.abs(),shadow.offset.dy.abs());
      reach=math.max(reach,extent+shadow.blurRadius*1.5);
    }
    // Shadow extends beyond an italic glyph, not instead of its overhang.
    inkPad=(reach+slant).ceilToDouble();
    final gift=event.kind==ChatKind.gift?event.gift:null;
    final icon=textOnly || gift==null?null:pool.giftIcon(gift.icon);
    if (gift!=null) prefix=(icon==null?'◆ ':' ')+prefix;
    // A quantity suffix leaves all original emote offsets intact. Never
    // index a translated or shortened label with old spans.
    final inline=!textOnly && event.emotes.isNotEmpty && text.startsWith(event.text);
    if (!inline && icon==null) {
      final ink=prints.acquire(prefix+single(text),style,inkPad,
          reuse:event.kind!=ChatKind.local);
      _ink=ink;
      size=ink.size;
      return;
    }
    final slots = <PlaceholderDimensions>[];
    final spans = <InlineSpan>[];
    void picture(_Clip clip,String code) {
      // The same emote can fill all 24 slots of one message. Measure its
      // fallback once, while retaining a separate clip lease for each slot.
      final fallback = _fallbacks.putIfAbsent(code,()=>TextPainter(
          text:TextSpan(text:code,style:style),textDirection:TextDirection.ltr,maxLines:1)..layout());
      final height = (style.fontSize ?? 18)*1.25;
      slots.add(PlaceholderDimensions(size:Size(fallback.width.clamp(height,height*2.5).toDouble(),height),
        alignment:PlaceholderAlignment.middle));
      spans.add(const WidgetSpan(alignment:PlaceholderAlignment.middle,child:SizedBox.shrink()));
      _held.add((clip,fallback));
    }
    // Reserve the gift's slot even if the poster arrives after admission.
    if (icon!=null) picture(icon,'◆');
    if (prefix.isNotEmpty) spans.add(TextSpan(text:prefix));
    int from = 0;
    if (inline) {
      for (final e in event.pictures) {
        final clip = pool.acquire(e);
        if (from < e.start) spans.add(TextSpan(text:single(text.substring(from,e.start))));
        final code=_pictureFallback(single(text.substring(e.start,e.end)));
        if (clip==null) {
          spans.add(TextSpan(text:code));
        } else {
          picture(clip,code);
        }
        from = e.end;
      }
    }
    if (from < text.length) spans.add(TextSpan(text:single(text.substring(from))));
    _line = TextPainter(text:TextSpan(style:style,children:spans),
        textDirection:TextDirection.ltr,maxLines:1);
    if (slots.isNotEmpty) _line.setPlaceholderDimensions(slots);
    _line.layout();
    size=Size(_line.width+inkPad*2,_line.height+inkPad*2);
    _boxes=_line.inlinePlaceholderBoxes;
  }
  static final _breaks=RegExp(r'[\r\n\v\f\u0085\u2028\u2029]+');
  static String single(String text)=>text.replaceAll(_breaks,' ');
  final double opacity;
  final bool motion;
  late final _fallbacks=<String,TextPainter>{};
  final _held = <(_Clip,TextPainter)>[];
  late final TextPainter _line;
  late final double inkPad;
  _FlightInk? _ink;
  List<ui.TextBox>? _boxes;
  late final Size size;
  double get width => size.width;
  double get height => size.height;

  // A pinned message can stay in the same location for several seconds.
  // Track the actual image identity to notice a late poster and frame changes.
  // Pending, failed and still images can use the fixed-label wake timer.
  // Only a completely decoded animation changes between those wakeups.
  int nextInkChangeUs(Duration age,int remaining,void Function(_Clip) watch) {
    if (_held.isEmpty || _boxes==null) return remaining;
    final count=math.min(_held.length,_boxes!.length);
    for (var i=0;i<count;i++) {
      final clip=_held[i].$1;
      if (!clip.ready.isCompleted) {
        watch(clip);
      } else if (motion && clip.frames.length>1) {
        final index=clip.indexAt(age.inMilliseconds);
        remaining=math.min(remaining,clip.untilChangeUs(age.inMicroseconds,index));
      }
    }
    return remaining;
  }
  final _painted=<ui.Image?>[];
  bool needsFrame(Duration now) {
    if (_held.isEmpty || _boxes==null) return false;
    final count=math.min(_held.length,_boxes!.length);
    for (var i=0;i<count;i++) {
      if (i>=_painted.length ||
          !identical(_painted[i],_held[i].$1.at(motion?now.inMilliseconds:0))) return true;
    }
    return false;
  }

  void paint(Canvas canvas,Offset origin,Duration now) {
    final ink=_ink;
    if (ink!=null) {
      ink.draw(canvas,origin);
      return;
    }
    final offset=origin+Offset(inkPad,inkPad);
    _line.paint(canvas,offset);
    if (_held.isEmpty) return;
    final boxes = _boxes;
    if (boxes == null) return;
    for (var i=0; i < boxes.length && i < _held.length; i++) {
      final (clip,code) = _held[i];
      final rect = boxes[i].toRect().shift(offset);
      final image = clip.at(motion ? now.inMilliseconds : 0);
      if (i==_painted.length) {
        _painted.add(image);
      } else {
        _painted[i]=image;
      }
      if (image != null) {
        paintImage(canvas:canvas,rect:rect,image:image,fit:BoxFit.contain,opacity:opacity);
      } else if (code.width > 0) {
        final ratio = math.min(1.0,math.min(rect.width/code.width,rect.height/code.height));
        canvas.save();
        canvas.translate(rect.center.dx,rect.center.dy);
        canvas.scale(ratio);
        code.paint(canvas,Offset(-code.width/2,-code.height/2));
        canvas.restore();
      }
    }
  }
  void dispose() {
    final ink=_ink;
    if (ink!=null) {
      ink.release();
      return;
    }
    _painted.clear();
    _line.dispose();
    for (final slot in _held) { slot.$1.release(); }
    if (_held.isNotEmpty) {
      for (final fallback in _fallbacks.values) { fallback.dispose(); }
      _fallbacks.clear();
    }
    _held.clear();
  }
}
