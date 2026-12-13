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
    return pending;
  }
  final _queue = <_Clip>[];
  int _workers = 0, _frames = 0, _bytes = 0;

  _Clip? acquire(ChatEmote e) {
    final key = (e.url,e.asset,e.range);
    final old = _live[key];
    if (old != null) {
      old.users++;
      return old;
    }
    if (_live.length >= 72 || _queue.length >= 32) return null;
    final clip = _Clip(this,key);
    _live[key] = clip;
    _queue.add(clip);
    _schedule();
    return clip;
  }

  void _schedule() {
    while (_workers < 2 && _queue.isNotEmpty) {
      final item = _queue.removeAt(0);
      _workers++;
      unawaited(item.load().whenComplete(() {
        _workers--;
        _schedule();
      }));
    }
  }

  void drop(_Clip item) {
    _live.remove(item.key);
    _queue.remove(item);
    item.job?.release();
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
  final frames = <(ui.Image,int)>[];
  int users = 1, duration = 0;
  CoverRequest? job;
  bool get alive => users > 0;
  void release() {
    if (--users == 0) owner.drop(this);
  }

  Future<void> load() async {
    try {
      final asset = key.$2;
      if (asset != null && asset.startsWith('assets/') && !asset.contains('..')) {
        try {
          final bin = await owner.open(asset);
          final (start,size) = key.$3 ?? (0,bin.lengthInBytes);
          if (alive && start >= 0 && size > 0 && size <= 4194304 && start+size <= bin.lengthInBytes) {
            await _decode(Uint8List.sublistView(bin,start,start+size));
          }
        } catch (_) { /* Try the provider picture when the bundled one is missing. */ }
      }
      if (!alive || frames.isNotEmpty || key.$1.scheme != 'https') return;
      final request = owner.covers.watch(key.$1);
      job = request;
      final bytes = await request.image;
      if (alive && bytes != null && bytes.isNotEmpty && bytes.length <= 4194304) await _decode(bytes);
    } catch (_) {
      // The sender's original text stays legible even when a codec fails.
    } finally {
      job?.release();
      job = null;
      ready.complete();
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
      for (var i = 0; i < count && alive; i++) {
        if (owner._frames >= 320 || owner._bytes + width*height*4 > limit) break;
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
        if (!alive || image.width > 256 || image.height > 96 || owner._bytes + size > limit) {
          image.dispose();
          break;
        }
        owner._bytes += size;
        owner._frames++;
        duration += next.duration.inMilliseconds.clamp(24,10000);
        frames.add((image,duration));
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

  ui.Image? at(int milliseconds) {
    if (frames.isEmpty) return null;
    if (frames.length == 1 || !ready.isCompleted) return frames.first.$1;
    final t = milliseconds % duration;
    int a = 0,b = frames.length-1;
    while (a < b) {
      final m = (a+b) ~/ 2;
      if (t < frames[m].$2) { b = m; } else { a = m+1; }
    }
    return frames[a].$1;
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

class _ChatPictureState extends State<_ChatPicture> with SingleTickerProviderStateMixin {
  _Clip? _clip;
  late final AnimationController _time = AnimationController(vsync:this);
  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _syncMotion();
  }

  void _syncMotion() {
    final clip = _clip;
    if (_reduceMotion || clip == null || !clip.ready.isCompleted || clip.frames.length < 2) {
      if (_time.isAnimating) _time.stop();
      return;
    }
    if (!_time.isAnimating) {
      _time.duration = Duration(milliseconds:clip.duration);
      _time.repeat();
    }
  }

  @override
  void initState() {
    super.initState();
    _watch();
  }
  void _watch() {
    final clip = widget.pool.acquire(widget.picture);
    _clip = clip;
    if (clip == null) return;
    unawaited(clip.ready.future.then<void>((_) {
      if (!mounted || !identical(clip,_clip)) return;
      _syncMotion();
      setState(() {});
    }));
  }
  @override
  void didUpdateWidget(_ChatPicture old) {
    super.didUpdateWidget(old);
    if (old.picture.url != widget.picture.url || old.picture.asset != widget.picture.asset ||
        old.picture.range != widget.picture.range || old.pool != widget.pool) {
      _time.stop();
      _clip?.release();
      _watch();
    }
  }
  @override
  Widget build(BuildContext context) {
    final clip = _clip;
    if (clip == null || clip.frames.isEmpty) return Text(widget.code,style:widget.style,maxLines:1,overflow:TextOverflow.ellipsis);
    final size = MediaQuery.textScalerOf(context).scale(widget.size);
    final still = _reduceMotion || clip.frames.length == 1;
    Widget picture(int ms) => RawImage(image:clip.at(ms),width:size,height:size,fit:BoxFit.contain);
    return Semantics(label:widget.code,image:true,child:RepaintBoundary(child:still ? picture(0) :
        AnimatedBuilder(animation:_time,builder:(_,_) => picture((_time.value*clip.duration).floor()))));
  }
  @override
  void dispose() {
    _time.dispose();
    _clip?.release();
    super.dispose();
  }
}

TextSpan _chatContent(ChatEvent event,Covers covers,{required bool textOnly,
    TextStyle? style,double size = 18}) {
  if (textOnly || event.emotes.isEmpty) return TextSpan(text:event.text,style:style);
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
      _PicturePool pool,bool textOnly,this.opacity,this.motion) {
    final slots = <PlaceholderDimensions>[];
    final spans = <InlineSpan>[];
    String single(String input) => input.replaceAll(RegExp(r'[\r\n]+'),' ');
    if (prefix.isNotEmpty) spans.add(TextSpan(text:prefix));
    int from = 0;
    if (!textOnly) {
      for (final e in event.pictures.take(12)) {
        final clip = pool.acquire(e);
        if (clip == null) continue;
        if (from < e.start) spans.add(TextSpan(text:single(text.substring(from,e.start))));
        final code = single(text.substring(e.start,e.end));
        final fallback = TextPainter(text:TextSpan(text:code,style:style),
          textDirection:TextDirection.ltr,maxLines:1)..layout();
        final height = (style.fontSize ?? 18)*1.25;
        slots.add(PlaceholderDimensions(size:Size(fallback.width.clamp(height,height*2.5),height),
          alignment:PlaceholderAlignment.middle));
        spans.add(const WidgetSpan(alignment:PlaceholderAlignment.middle,child:SizedBox.shrink()));
        _held.add((clip,fallback));
        from = e.end;
      }
    }
    if (from < text.length) spans.add(TextSpan(text:single(text.substring(from))));
    _line = TextPainter(text:TextSpan(style:style,children:spans),
        textDirection:TextDirection.ltr,maxLines:1);
    if (slots.isNotEmpty) _line.setPlaceholderDimensions(slots);
    _line.layout();
  }
  final double opacity;
  final bool motion;
  final _held = <(_Clip,TextPainter)>[];
  late final TextPainter _line;
  double get width => _line.width;
  double get height => _line.height;
  Size get size => _line.size;

  void paint(Canvas canvas,Offset offset,Duration now) {
    _line.paint(canvas,offset);
    if (_held.isEmpty) return;
    final boxes = _line.inlinePlaceholderBoxes;
    if (boxes == null) return;
    for (var i=0; i < boxes.length && i < _held.length; i++) {
      final (clip,code) = _held[i];
      final rect = boxes[i].toRect().shift(offset);
      final image = clip.at(motion ? now.inMilliseconds : 0);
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
    _line.dispose();
    for (final (clip,fallback) in _held) {
      clip.release();
      fallback.dispose();
    }
    _held.clear();
  }
}
