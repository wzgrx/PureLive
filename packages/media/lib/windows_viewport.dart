part of 'astra_media.dart';

typedef _ViewBudget=({int width,int height,String fit});

/// Bounds belong to the decoder, not a slot number. Moving a tile can
/// mount the new view before the old view's dispose callback arrives.
final class _WindowBudget {
  _WindowBudget(this.decoder);
  final MpvDecoder decoder;
  static const _channel=MethodChannel('com.alexmercerind/media_kit_video');
  Object? _owner;
  Timer? _delay;
  int _stamp=0;
  int? _sentHandle;
  _ViewBudget? _wanted,_sent;

  void show(Object owner,_ViewBudget? budget) {
    if (decoder._closed) return;
    if (identical(owner,_owner) && _wanted==budget) return;
    _owner=owner;
    _wanted=budget;
    final stamp=++_stamp;
    _delay?.cancel();
    _delay=null;
    if (budget==null) {
      _reset();
    } else if (budget!=_sent) {
      // A continuous drag changes layout on every frame. Allocate only
      // after the tile settles, without restarting playback or the stream.
      _delay=Timer(Duration(milliseconds:_sent==null?16:140),()=>unawaited(_send(stamp,budget)));
    }
  }

  Future<void> _send(int stamp,_ViewBudget budget) async {
    try {
      final player=decoder._owner;
      if (player==null || decoder._closed || stamp!=_stamp) return;
      await decoder.controller.platform.future;
      if (stamp!=_stamp || decoder._closed) return;
      final handle=await player.handle;
      if (stamp!=_stamp || decoder._closed || !identical(player,decoder._owner)) return;
      _sentHandle=handle;
      _sent=budget;
      await _update(handle,budget);
    } catch (_) {
      // This is a presentation hint. A player that has already retired,
      // or an older plugin, may keep its normal output resolution.
      if (stamp==_stamp) _sent=null;
    }
  }

  static Future<void> _update(int handle,_ViewBudget? budget) async {
    await _channel.invokeMethod<void>('VideoOutputManager.SetViewport',{
      'handle':handle.toString(),
      'width':budget?.width.toString()??'null',
      'height':budget?.height.toString()??'null',
      'fit':budget?.fit??'contain',
    });
  }

  void _reset() {
    final handle=_sentHandle;
    _sentHandle=null;
    _sent=null;
    if (handle!=null) _update(handle,null).ignore();
  }

  void detach(Object owner) {
    if (!identical(owner,_owner)) return;
    // A transient reparent should not allocate an intervening 4K texture.
    _delay?.cancel();
    final stamp=++_stamp;
    _owner=null;
    _wanted=null;
    _delay=Timer(const Duration(milliseconds:120),(){
      if (stamp==_stamp) _reset();
    });
  }

  void close({required bool reusable}) {
    _stamp++;
    _delay?.cancel();
    _owner=null;
    if (reusable) _reset();
  }
}

class _WindowTile extends StatefulWidget {
  const _WindowTile({super.key,required this.target,required this.fit,required this.child});
  final _WindowBudget target;
  final BoxFit fit;
  final Widget child;
  @override
  State<_WindowTile> createState()=>_WindowTileState();
}

class _WindowTileState extends State<_WindowTile> {
  @override
  void didUpdateWidget(_WindowTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.target,widget.target)) oldWidget.target.detach(this);
  }
  @override
  void dispose() {
    widget.target.detach(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ratio=MediaQuery.devicePixelRatioOf(context);
    int bucket(double logical)=>(logical*ratio/64).ceil().clamp(1,128).toInt()*64;
    return LayoutBuilder(builder:(_,bounds) {
      if (widget.fit==BoxFit.none || !bounds.hasBoundedWidth || !bounds.hasBoundedHeight) {
        widget.target.show(this,null);
      } else if (bounds.maxWidth>0 && bounds.maxHeight>0) {
        final mode=switch(widget.fit) {
          BoxFit.cover || BoxFit.fill=>'cover',
          BoxFit.fitWidth=>'width',
          BoxFit.fitHeight=>'height',
          _=>'contain',
        };
        widget.target.show(this,(width:bucket(bounds.maxWidth),height:bucket(bounds.maxHeight),fit:mode));
      }
      return widget.child;
    });
  }
}
