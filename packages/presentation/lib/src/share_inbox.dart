part of '../astra_presentation.dart';

/// A share is only retired after it is handled or explicitly dismissed.
/// Native deliveries have priority over optional clipboard suggestions.
class _ShareInbox {
  _ShareInbox(this.client);
  final _ClientState client;
  static final _attached=Expando<_ShareInbox>();
  static void wake(Services services)=>_attached[services]?.ready();
  static void copiedMedia(Services services,String url) {
    _attached[services]?.client.lastClipboard=url.hashCode;
  }
  static const _channel=MethodChannel('astra/intake');
  final _queue=<({String text,SharedDocument? file,String? receipt,DateTime at})>[];
  Timer? _later;
  bool _wakeRequested=false;
  bool _busy=false,_readHost=false,_clipboard=false,_listening=false,_disposed=false;
  String? _pendingAck;
  StreamSubscription<void>? _shortcuts;
  bool _pollLauncher=false;
  ({String key,Room? room})? _launch;
  void _wakeLauncher() {
    if (_disposed || client.s.launcher==null) return;
    _pollLauncher=true;
    ready();
  }

  bool get _foreground=>!_disposed && client.mounted &&
      WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed;

  void resumed() {
    if(_disposed) return;
    if(!_listening) {
      _attached[client.s]=this;
      FocusManager.instance.addListener(ready);
      _listening=true;
      _shortcuts=client.s.launcherSignals.listen((_)=>_wakeLauncher());
    }
    _wakeLauncher();
    if (const {'android','ios','macos'}.contains(client.s.operatingSystem)) _readHost=true;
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
    _launch=null;
    unawaited(_shortcuts?.cancel());
  }

  void accept(String? text) {
    if(_disposed) return;
    if(text==null) {
      if (_busy || _queue.isNotEmpty) return;
      _clipboard=true;
    } else {
      final value=text.trim();
      if(value.isEmpty || value.length>16384 || _queue.any((item)=>item.text==value)) return;
      _clipboard=false;
      if(_queue.length>=SharedDocument.capacity) {
        _documentNotice('待处理的分享已满，请稍后重新分享');
        return;
      }
      _queue.add((text:value,file:null,receipt:null,at:DateTime.now()));
    }
    ready();
  }

  void ready() {
    if(!_foreground || _later!=null || (!_pollLauncher && _launch==null && !_readHost && !_clipboard && _queue.isEmpty)) return;
    if(_busy) { _wakeRequested=true; return; }
    _later=Timer(const Duration(milliseconds:220),() {
      _later=null;
      unawaited(_dispatch());
    });
  }

  void wakeNative() {
    if (_disposed) return;
    _readHost=true;
    ready();
  }

  void _documentNotice(String message) {
    final ctx=client.navigator.currentState?.overlay?.context;
    if (client.mounted && ctx!=null && ctx.mounted) client._backupNotice(ClientWords.of(ctx,message));
  }

  void acceptDocument(SharedDocument file) {
    if (_disposed) return;
    _clipboard=false;
    if (_queue.length>=SharedDocument.capacity) {
      _documentNotice('待处理的分享已满，请稍后重新分享');
      return;
    }
    _queue.add((text:'',file:file,receipt:null,at:DateTime.now()));
    ready();
  }

  Future<void> _read({bool receiptOnly=false}) async {
    _readHost=false;
    try {
      if (_pendingAck case final id?) {
        final accepted=await _channel.invokeMethod<bool>('acknowledge',id)
            .timeout(const Duration(seconds:8));
        if (accepted!=true) {
          // The previous item's TTL may have elapsed before a retry.
          // Never apply that receipt to the next item in its place.
          final head=await _channel.invokeMapMethod<String,String>('peek')
              .timeout(const Duration(seconds:8));
          if (head?['id']==id) throw const FormatException();
        }
        _pendingAck=null;
      }
      if (_disposed) return;
      if (receiptOnly || !_foreground) {
        _readHost=true;
        return;
      }
      final raw=await _channel.invokeMapMethod<String,String>('peek')
          .timeout(const Duration(seconds:8));
      if (_disposed || raw==null) return;
      final id=raw['id'],text=raw['text'];
      if (id==null || id.isEmpty || id.length>128) throw const FormatException();
      if (_queue.length>=SharedDocument.capacity) {
        _readHost=true;
        return;
      }
      final now=DateTime.now(),created=int.tryParse(raw['created']??'');
      final file=raw.containsKey('name') || raw.containsKey('error');
      // A broken host timestamp must not pin every later share behind it.
      // Keep legacy envelopes without a creation time, but never extend
      // the normal ten-minute window for a clock ahead of this client.
      final nowMs=now.millisecondsSinceEpoch;
      if (raw.containsKey('created') && (created==null || created<0 || created>nowMs+30000)) {
        if (file) _documentNotice('分享文件已过期，请重新分享');
        _pendingAck=id;
        _readHost=true;
        return;
      }
      final at=created==null || created>nowMs?now:DateTime.fromMillisecondsSinceEpoch(created);
      if (!file && (text==null || text.isEmpty || text.length>SharedText.maxLength)) {
        _pendingAck=id;
        _readHost=true;
        return;
      }
      _queue.add((text:file?'':text!,file:file?_hostDocument(_channel,id,raw):null,receipt:id,at:at));
      _clipboard=false;
    } on MissingPluginException {
      // Older hosts without a document inbox continue to accept text.
    } catch (_) {
      // Keep a failed receipt for the next resume or native notification.
      if (_foreground) _documentNotice('未能读取分享，下次回到应用会重试');
    }
  }

  Future<void> _dispatch() async {
    if(!_foreground || _busy) return;
    _busy=true;
    var deferred=false;
    try {
      if (_pollLauncher) {
        _pollLauncher=false;
        try { _launch=await client.s.launcher?.call(true)??_launch; } catch (_) {}
      }
      if (!_foreground) return;
      if (_launch case final action?) {
        if (!client._available() || !client._canOfferShare(clipboard:false)) {deferred=true;return;}
        _launch=null;
        _clipboard=false;
        if (action.key=='search') { await client._appleOpen(true); }
        else if (action.key=='records') { await client._recordingCenter(); }
        else if (action.room case final room?) {
          await client._interrupt(room,(present)=>_foreground && client._available() && present());
        }
        else {client._backupNotice('这条最近观看已失效，请从观看历史重新选择');}
        return;
      }
      // Do not let a later clipboard suggestion overtake a receipt.
      // Peek is serialized with acknowledgement and never destructive.
      if(_readHost && _queue.isEmpty) await _read();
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
      if (DateTime.now().difference(item.at)<SharedDocument.lifetime) {
        if (!client._canOfferShare(clipboard:false)) { deferred=true; return; }
        final handled=item.file==null?await client._offerInput(item.text):
            await client._offerDocument(item.file!,item.at);
        if (!handled) { deferred=true; return; }
      } else if (item.file!=null) {
        _documentNotice('分享文件已过期，请重新分享');
      }
      if(_disposed) return;
      _queue.removeAt(0);
      if(item.receipt!=null) {
        _pendingAck=item.receipt;
        _readHost=true;
        // Retire the exact import now. A subsequent local dialog, launcher
        // action or background transition can otherwise delay the receipt
        // for minutes and cause a completed import to reappear on restart.
        if (_foreground) await _read(receiptOnly:true);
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
      scrollable:true,title:AstraText(title),
      content:room==null || direct?
        AstraText(room==null?'解析直播短链接并查看房间？':'打开分享的媒体直链？'):
        room.id.source=='replay'?Row(children:[
          const Icon(Icons.movie_outlined),const SizedBox(width:12),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
            const AstraText('视频',style:TextStyle(fontWeight:FontWeight.bold)),
            Text(_sharedVideoLabel(c,room),maxLines:2,overflow:TextOverflow.ellipsis),
          ])),
        ]):Row(children:[
          _ProfileMark(s,room),const SizedBox(width:12),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
            Text(room.name,maxLines:2,overflow:TextOverflow.ellipsis,
              style:const TextStyle(fontWeight:FontWeight.bold)),
            Text(_profileLabel(s,room),maxLines:2,overflow:TextOverflow.ellipsis),
          ])),
        ]),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(c,false),child:const AstraText('忽略')),
        FilledButton(onPressed:()=>Navigator.pop(c,true),child:const AstraText('打开')),
      ]))==true;
  }

  Future<bool> _offerInput(String? incoming) async {
    final clipboard=incoming==null;
    if(!_canOfferShare(clipboard:clipboard)) return false;
    final intent=_roomIntent;
    final target=playback.currentState;
    final original=target?.room.id;
    // A later manual selection wins even if a redirect finishes while the
    // same Navigator and the same player widget are still mounted.
    bool superseded()=>intent!=_roomIntent || !identical(target,playback.currentState) ||
        original!=playback.currentState?.room.id;
    occupied=true;
    var confirmed=false;
    try {
      final text=incoming??(await Clipboard.getData(Clipboard.kTextPlain))?.text;
      if(!mounted || text==null || text.trim().isEmpty || text.length>16384) return true;
      if(superseded()) return true;
      if(clipboard && (_writtenShares.contains(text.trim()) || lastClipboard==text.hashCode)) return true;
      final ctx=navigator.currentState?.overlay?.context;
      if(ctx==null || !ctx.mounted || WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed) return false;
      if(clipboard && navigator.currentState?.canPop()!=false) return true;
      lastClipboard=text.hashCode;
      final choices=_roomInputs(s,text,resources:true);
      if(choices.isEmpty) {
        if(!clipboard) notice(ctx,ClientWords.of(ctx,'分享内容中未找到支持的直播间'));
        return true;
      }
      final selected=choices.length==1?choices.first:await _selectInput(ctx,s,choices);
      if (superseded()) return true;
      if(!mounted || !ctx.mounted || WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed) return false;
      if (selected==null) return true;
      final identified=s.catalog.identify(selected);
      final resource=_resourceKind(selected,identified);
      // The resource sheet already requires an explicit action before
      // reading the address, importing anything or starting playback.
      if(resource==null && (identified==null || identified.id.source=='direct' ||
          RoomShare.decode(selected)!=null || SharedText.envelope(text.trim()) ||
          choices.length==1 && (clipboard || s.operatingSystem=='ios' || playback.currentState!=null))) {
        final accepted=await _confirmIncoming(ctx,identified,clipboard:clipboard);
        if (superseded()) return true;
        if (!mounted || !ctx.mounted || WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed) return false;
        if (!accepted) return true;
      }
      if(!mounted || !ctx.mounted || WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed) return false;
      if (superseded()) return true;
      confirmed=true;
      bool available()=>mounted && ctx.mounted &&
          WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed &&
          _dock._top is! PopupRoute && !_dock._moving && !_TvEditor.of(s).active;
      bool owned()=>!superseded() && available();
      final Room? room;
      if (resource!=null) {
        final route=_dock._top;
        bool active()=>owned() && identical(route,_dock._top);
        var delivered=false;
        room=await _openResource(ctx,s,selected,resource,active,delivered:()=>delivered=true);
        // A completed browser handoff can move us into the background.
        // It must not prompt for the same incoming item on return.
        if (delivered || superseded()) return true;
        if (!active()) return false;
        if (room==null) return true;
      } else {
        final lookup=await _locateChosenShare(ctx,s,selected,owned);
        if (superseded()) return true;
        if (lookup.offered && lookup.room==null) return available();
        room=lookup.room;
      }
      if (superseded()) return true;
      // A background transition or another active editor is temporary.
      // Do not dequeue and acknowledge an incoming share as a cancellation.
      if (!available()) return false;
      if(room==null || room.id.source=='file' || room.link?.scheme=='file') {
        notice(ctx,ClientWords.of(ctx,'未识别直播间链接，请检查原始地址或分享内容'));
        return true;
      }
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
    } catch (error) {
      if (!clipboard && !superseded() && (!mounted ||
          WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed ||
          _dock._top is PopupRoute || _dock._moving || _TvEditor.of(s).active)) return false;
      final ctx=navigator.currentState?.overlay?.context;
      if ((!clipboard || confirmed) && !superseded() && ctx!=null && ctx.mounted &&
          WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed) {
        notice(ctx,ClientWords.of(ctx,error is Failure?error.description:'链接解析失败，请稍后重试'));
      }
      return true;
    } finally { occupied=false; if(mounted) _AppleKeysState.refresh(s); }
  }
}
