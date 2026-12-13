part of '../astra_presentation.dart';

/// A share is only retired after it is handled or explicitly dismissed.
/// Native deliveries have priority over optional clipboard suggestions.
class _ShareInbox {
  _ShareInbox(this.client);
  final _ClientState client;
  static final _attached=Expando<_ShareInbox>();
  static void wake(Services services)=>_attached[services]?.ready();
  static const _channel=MethodChannel('astra/intake');
  final _queue=<({String text,String? receipt,DateTime at})>[];
  Timer? _later;
  bool _wakeRequested=false;
  bool _busy=false,_readIOS=false,_clipboard=false,_listening=false,_disposed=false;
  String? _pendingAck;

  bool get _foreground=>!_disposed && client.mounted &&
      WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed;

  void resumed() {
    if(_disposed) return;
    if(!_listening) {
      _attached[client.s]=this;
      FocusManager.instance.addListener(ready);
      _listening=true;
    }
    if(client.s.operatingSystem=='ios') _readIOS=true;
    ready();
  }

  void suspend() {
    _later?.cancel();
    _later=null;
    _clipboard=false;
  }

  void dispose() {
    _disposed=true;
    if(_listening) {
      FocusManager.instance.removeListener(ready);
      if(identical(_attached[client.s],this)) _attached[client.s]=null;
    }
    suspend();
    _queue.clear();
  }

  void accept(String? text) {
    if(_disposed) return;
    if(text==null) {
      if(_busy || _queue.isNotEmpty || _readIOS) return;
      _clipboard=true;
    } else {
      final value=text.trim();
      if(value.isEmpty || value.length>16384 || _queue.any((item)=>item.text==value)) return;
      _clipboard=false;
      if(_queue.length>=12) {
        client._backupNotice('待处理的分享已满，请稍后重新分享');
        return;
      }
      _queue.add((text:value,receipt:null,at:DateTime.now()));
    }
    ready();
  }

  void ready() {
    if(!_foreground || _later!=null || (!_readIOS && !_clipboard && _queue.isEmpty)) return;
    if(_busy) { _wakeRequested=true; return; }
    _later=Timer(const Duration(milliseconds:220),() {
      _later=null;
      unawaited(_dispatch());
    });
  }

  Future<void> _read() async {
    _readIOS=false;
    try {
      if(_pendingAck case final id?) {
        await _channel.invokeMethod<bool>('acknowledge',id);
        _pendingAck=null;
      }
      final raw=await _channel.invokeMapMethod<String,String>('peek');
      if(_disposed || raw==null) return;
      final id=raw['id'],text=raw['text'];
      if(id==null || text==null || text.isEmpty || text.length>16384) return;
      final created=int.tryParse(raw['created']??'');
      _queue.add((text:text,receipt:id,at:created==null?DateTime.now():
          DateTime.fromMillisecondsSinceEpoch(created)));
      _clipboard=false;
    } on MissingPluginException {
      // Older host binaries do not have a share extension.
    } on PlatformException {
      if(_foreground) client._backupNotice('未能读取分享，下次回到应用会重试');
    }
  }

  Future<void> _dispatch() async {
    if(!_foreground || _busy) return;
    _busy=true;
    var deferred=false;
    try {
      if(_readIOS && _queue.isEmpty) await _read();
      if(!_foreground) return;
      if(_queue.isEmpty) {
        if(_clipboard && client._canOfferShare(clipboard:true)) {
          _clipboard=false;
          await client._offerInput(null);
        }
        _clipboard=false;
        return;
      }
      final item=_queue.first;
      if(DateTime.now().difference(item.at)<const Duration(minutes:10)) {
        if(!client._canOfferShare(clipboard:false)) { deferred=true; return; }
        if(!await client._offerInput(item.text)) { deferred=true; return; }
      }
      if(_disposed) return;
      _queue.removeAt(0);
      if(item.receipt!=null) {
        _pendingAck=item.receipt;
        _readIOS=true;
      }
    } finally {
      _busy=false;
      if(!deferred || _wakeRequested) ready();
      _wakeRequested=false;
    }
  }
}

extension _SharePresenter on _ClientState {
  bool _canOfferShare({required bool clipboard}) {
    final nav=navigator.currentState;
    if(!mounted || occupied || nav==null || _dock._moving || _dock._top is PopupRoute ||
        _TvEditor.of(s).active || WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed) return false;
    final focus=FocusManager.instance.primaryFocus?.context;
    if(focus!=null && focus.mounted && (focus.widget is EditableText ||
        focus.findAncestorWidgetOfExactType<EditableText>()!=null)) return false;
    if(clipboard) return !nav.canPop() && store.preference('detectClipboardRooms')==true;
    final player=playback.currentState;
    if(_dock.ready) return !nav.canPop();
    if(player==null) return !pushing && !nav.canPop();
    return player.mounted && !player.floating && !player.leaving && !player.locked &&
        ModalRoute.of(player.context)?.isCurrent==true;
  }

  Future<bool> _confirmIncoming(BuildContext ctx,Room? room,{required bool clipboard}) async {
    final direct=room?.id.source=='direct';
    final title=clipboard?'发现剪贴板中的链接':'在 PureLive 中打开？';
    return await showDialog<bool>(context:ctx,builder:(c)=>AlertDialog(
      scrollable:true,title:Text(title),
      content:room==null || direct?
        Text(room==null?'解析直播短链接并查看房间？':'打开分享的媒体直链？'):
        Row(children:[
          _ProfileMark(s,room),const SizedBox(width:12),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
            Text(room.name,maxLines:2,overflow:TextOverflow.ellipsis,
              style:const TextStyle(fontWeight:FontWeight.bold)),
            Text(_profileLabel(s,room),maxLines:2,overflow:TextOverflow.ellipsis),
          ])),
        ]),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('忽略')),
        FilledButton(onPressed:()=>Navigator.pop(c,true),child:const AstraText('打开')),
      ]))==true;
  }

  Future<bool> _offerInput(String? incoming) async {
    final clipboard=incoming==null;
    if(!_canOfferShare(clipboard:clipboard)) return false;
    occupied=true;
    try {
      final text=incoming??(await Clipboard.getData(Clipboard.kTextPlain))?.text;
      if(!mounted || text==null || text.trim().isEmpty || text.length>16384) return true;
      if(clipboard && (_writtenShares.contains(text.trim()) || lastClipboard==text.hashCode)) return true;
      final ctx=navigator.currentState?.overlay?.context;
      if(ctx==null || !ctx.mounted || WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed) return false;
      if(clipboard && navigator.currentState?.canPop()!=false) return true;
      lastClipboard=text.hashCode;
      final choices=_roomInputs(s,text);
      if(choices.isEmpty) {
        if(!clipboard) notice(ctx,'分享内容中未找到支持的直播间');
        return true;
      }
      final selected=choices.length==1?choices.first:await _selectInput(ctx,s,choices);
      if(selected==null) return true;
      if(!mounted || !ctx.mounted) return false;
      final identified=s.catalog.identify(selected);
      if(identified==null || identified.id.source=='direct' || choices.length==1 &&
          (clipboard || s.operatingSystem=='ios' || RoomShare.decode(selected)!=null ||
           playback.currentState!=null)) {
        if(!await _confirmIncoming(ctx,identified,clipboard:clipboard)) return true;
      }
      if(!mounted || !ctx.mounted || WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed) return false;
      final room=identified??await s.catalog.locate(selected).timeout(const Duration(seconds:12));
      if(!mounted || !ctx.mounted) return false;
      if(room==null) { notice(ctx,'短链接没有指向可识别的直播间');return true; }
      if(WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed || _dock._top is PopupRoute ||
          _dock._moving || _TvEditor.of(s).active) return false;
      final playing=playback.currentState;
      if(_dock.ready) {
        unawaited(open(room));
      } else if(playing!=null) {
        if(playing.locked || playing.leaving || playing.floating ||
            ModalRoute.of(playing.context)?.isCurrent!=true) return false;
        await playing.switchTo(room);
      } else {
        if(navigator.currentState?.canPop()!=false || pushing) return false;
        unawaited(open(room));
      }
      return true;
    } catch (_) {
      final ctx=navigator.currentState?.overlay?.context;
      if(!clipboard && ctx!=null && ctx.mounted) notice(ctx,'打开分享失败，请尝试直接粘贴完整链接');
      return true;
    } finally { occupied=false; }
  }
}
