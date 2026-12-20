part of '../astra_presentation.dart';

/// A background Activity cannot draw the Flutter flight canvas over a native
/// TextureView. Reuse accepted room events, with a single in-flight paint and
/// local sequence numbers for withdrawal. No second connection or chat log.
final class _OverlayRelay {
  _OverlayRelay._(this._room,this._window,this._send,this._settings)
      : _owner=_room.session.active,_roomId=_room.room.id {
    _art=_OverlayArt(_poolFor(_room.widget.s.covers),_send,
        ()=>_active && _window.overlayVisible(_room) && _room.session.stage==Stage.playing &&
            _room.chat && _room._masterChat && !_room._onlySound && !_room._finished);
    _events=_room.input.stream.listen(_receive);
  }

  static _OverlayRelay? connect(_Playing room) {
    final window=room.widget.s.window;
    if (window is! OverlayChatSink || !room.chat || !room._masterChat || room._onlySound) return null;
    final sink=window as OverlayChatSink;
    final store=room.widget.s.library;
    Object read(String key)=>preferenceRules[key]!.normalize(store.preference(key));
    if (read('enablePipDanmaku')!=true || store.preference('pipChat')==false) return null;
    final send=sink.bindOverlayChat(room);
    if (send==null) return null;
    return _OverlayRelay._(room,sink,send,{
      'frameLimit':FlightCadence.limit(compact:true,automatic:read('pipDanmakuAutoFps')==true,
          configured:read('pipDanmakuFps') as int,mode:read('refreshRateMode') as String),
      for (final key in const [
        'pipDanmakuArea','pipDanmakuFontSize','pipDanmakuFontWeight','pipDanmakuAutoScale',
        'pipDanmakuSpeed','pipDanmakuOpacity',
        'pipDanmakuMaxVisibleCount','pipDanmakuEmitInterval','pipDanmaNoEmojiMode',
        'pipDanmakuUseOriginalColor','pipDanmakuColor','enableDanmakuStroke','danmakuFontBorder',
        'danmakuScrollEnabled','danmakuReverse','danmakuTopEnabled','danmakuBottomEnabled',
        'danmakuFixedSeconds',
      ]) key:read(key),
    });
  }

  final _Playing _room;
  final OverlayChatSink _window;
  final RoomId _roomId;
  final Decoder? _owner;
  final OverlayPaint _send;
  late final _OverlayArt _art;
  final Json _settings;
  late final StreamSubscription<_ChatPaint> _events;
  final _sent=<int,ChatEvent>{};
  final _remove=<int>{};
  Duration _next=Duration.zero;
  bool _sending=false,_closed=false;
  int _serial=0;

  bool get _active=>!_closed && _room.mounted && !_room.leaving && _room.floating &&
      _room.room.id==_roomId && identical(_room.session.active,_owner);

  void _receive(_ChatPaint data) {
    if (!_active) {close();return;}
    final event=data.event;
    if (event.kind==ChatKind.deletion) {
      removeWhere(event.withdraws);
      return;
    }
    if (!_window.overlayVisible(_room)) {
      _art.clear();
      _sent.clear();
      _remove.clear();
      _next=Duration.zero;
      return;
    }
    if (_sending || !_room.chat || !_room._masterChat || _room._onlySound ||
        _room._finished || _room.session.stage!=Stage.playing ||
        event.kind==ChatKind.gift && !_room._gifts.fly) return;
    final now=_ChatPaint.clock.elapsed;
    if (now>data.arrival+data.lifetime || now<_next) return;
    final local=event.kind==ChatKind.local,gift=event.kind==ChatKind.gift;
    final scroll=local || gift || _settings['danmakuScrollEnabled']==true;
    final upper=!local && !gift && _settings['danmakuTopEnabled']==true;
    final lower=!local && !gift && _settings['danmakuBottomEnabled']==true;
    if (!scroll && !upper && !lower) return;
    final words=_flightWords(_room.context,data,plain:_settings['pipDanmaNoEmojiMode']==true,
        showNames:_room.showNames,streamer:_room.room.name);
    if (words==null) return;
    final line=_art.describe(event,words,plain:_settings['pipDanmaNoEmojiMode']==true);
    if (line.text.isEmpty || line.text.length>1024) return;
    final tint=data.tint;
    final color=tint!=null?Color.lerp(tint,Colors.white,.35)!.toARGB32():
        _settings['pipDanmakuUseOriginalColor']==true?event.color:_settings['pipDanmakuColor'] as int;
    final step=(_settings['pipDanmakuEmitInterval'] as num)*1000;
    _next=now+Duration(milliseconds:step.round());
    final id=++_serial;
    // Expire the native copy as well before discarding the withdrawal key.
    if (_sent.length>=40) {
      final oldest=_sent.keys.first;
      _remove.add(oldest);
      _sent.remove(oldest);
    }
    _sent[id]=event;
    unawaited(_flush({'number':id,'text':line.text,'color':color & 0xffffff,
      if (line.slots.isNotEmpty) 'slots':line.slots,
      'scroll':scroll,'top':upper,'bottom':lower,'style':_settings}));
  }

  void removeWhere(bool Function(ChatEvent) matches) {
    if (!_active) return;
    _sent.removeWhere((id,event){
      if (!matches(event)) return false;
      _remove.add(id);
      return true;
    });
    if (_remove.isNotEmpty && !_sending) unawaited(_flush(null));
  }

  void suspend() {
    if (_active && _sent.isNotEmpty) clear();
    else _art.clear();
  }

  void clear() {
    if (!_active) return;
    _sent.clear();
    _remove.clear();
    _art.clear();
    _next=Duration.zero;
    // Invalidate a line still waiting for the selected font. Once Android
    // has the line, channel ordering places this clear immediately after it.
    unawaited(_send({'clear':true}));
  }

  Future<void> _flush(Json? line) async {
    if (!_active || _sending) return;
    _sending=true;
    try {
      do {
        final message=<String,Object?>{
          if (_remove.isNotEmpty) 'remove':_remove.toList(growable:false),
          ...?line,
        };
        _remove.clear();
        line=null;
        final wanted=await _send(message);
        if (wanted==null) {close();return;}
        // Process any queued withdrawal first. Do not start work for
        // an entry removed while Android was measuring the line.
        if (_active && _remove.isEmpty) _art.request(wanted);
      } while (_active && _remove.isNotEmpty);
    } finally { _sending=false; }
  }

  void close({bool reset=false}) {
    if (_closed) return;
    // This reset is ordered before a replacement relay on the same channel,
    // even if the previous draw has not yet returned its acknowledgement.
    if ((reset || _sending) && _active) unawaited(_send({'clear':true}));
    _closed=true;
    _art.clear();
    unawaited(_events.cancel());
    _sent.clear();
    _remove.clear();
  }
}
