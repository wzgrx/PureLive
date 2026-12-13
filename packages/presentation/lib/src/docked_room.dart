part of '../astra_presentation.dart';

/// The same keyed room is moved between a page and the app's floating layer.
/// The two destinations change synchronously, within one Flutter frame.
final class _RoomDock extends NavigatorObserver {
  _RoomDock(this.client);
  final _ClientState client;
  final item=ValueNotifier<_RoomScreen?>(null);
  final blocked=ValueNotifier(false);
  Route<dynamic>? _top;
  bool _disposed=false,_moving=false,_held=false;
  int preferencesRevision=0;
  bool get active=>item.value!=null;
  bool get available=>!_disposed && !client.tv && client.s.desktop==null &&
      const {'android','ios'}.contains(client.s.operatingSystem);
  bool get ready=>active && !_moving && _top is! PopupRoute && !_disposed;
  _WallpaperHandoff get _pool=>_handoff(client.s);

  @override
  void didChangeTop(Route<dynamic> topRoute,Route<dynamic>? previousTopRoute) {
    _top=topRoute;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_disposed && _top==topRoute) {
        blocked.value=topRoute is PopupRoute;
        if(!blocked.value && client.mounted) client._inbox.ready();
      }
    });
  }

  Widget host(Widget navigator) => ValueListenableBuilder(valueListenable:item,child:navigator,
      builder:(_,screen,child)=>Stack(fit:StackFit.expand,children:[
        child!,
        if (screen!=null) ValueListenableBuilder(valueListenable:blocked,child:screen,
          builder:(_,hidden,player)=>IgnorePointer(ignoring:hidden,child:ExcludeSemantics(
            excluding:hidden,child:Opacity(opacity:hidden?0:1,child:player)))),
      ]));

  void _release() {
    if (!_held) return;
    _held=false;
    _pool.resume();
  }

  void minimize(_Playing from) {
    if (!available || _moving || active || from.leaving || !from.mounted) return;
    final route=ModalRoute.of(from.context);
    if (route==null || !route.isCurrent || route.navigator!=navigator) return;
    _moving=true;
    scheduleMicrotask((){
      if (_disposed || !from.mounted || !route.isCurrent || from.leaving || !available ||
          !identical(client.playback.currentState,from)) {
        _moving=false;
        if(!_disposed && client.mounted) client._inbox.ready();
        return;
      }
      from._prepareDock();
      // Retain exclusive playback across removal of the original route.
      if (!_held) {
        _held=true;
        unawaited(_pool.hold());
      }
      item.value=from.widget;
      navigator!.removeRoute(route);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _moving=false;
        if(!_disposed && client.mounted) client._inbox.ready();
        if (!_disposed && active && client.mounted) client._dockChanged();
      });
    });
  }

  Future<void> restore({Room? next,Iterable<Room>? origin}) async {
    final current=client.playback.currentState;
    final nav=navigator;
    if (!ready || current==null || current.floating || nav==null || client.pushing) return;
    final screen=item.value!;
    _moving=true;
    client.pushing=true;
    try {
      current._prepareRestore();
      final different=next!=null && (next.id!=current.room.id || next.chatRoom!=current.room.chatRoom ||
          next.timeshift?.start!=current.room.timeshift?.start);
      final target=next??current.room;
      if(next!=null) current._relatedOrder=origin is _RelatedOrigin?origin.rooms:null;
      final restored=different?_RoomScreen(client.s,target,origin:List<Room>.unmodifiable(origin??const <Room>[]),
          related:origin is _RelatedOrigin,
          refreshFollows:client.refresh,dock:this,key:client.playback):screen;
      final route=client._playerRoute(restored);
      final finished=nav.push<void>(route);
      item.value=null;
      if (different) unawaited(current.switchTo(target));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _moving=false;
        if(!_disposed && client.mounted) client._inbox.ready();
        if (!_disposed && current.mounted && route.isCurrent) {
          current._cinemaFocus.requestFocus();
          current._reveal();
        }
      });
      await finished;
      await route.completed;
    } finally {
      if (!_disposed) {
        _moving=false;
        if(!_disposed && client.mounted) client._inbox.ready();
        client.pushing=false;
        if (!active) _release();
        if (client.mounted) client._dockChanged();
      }
    }
  }

  void close() {
    if (!active || _disposed || _moving) return;
    _moving=true;
    final current=client.playback.currentState;
    current?.exitRemote();
    current?._dropPress();
    item.value=null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed) return;
      _moving=false;
      if(client.mounted) client._inbox.ready();
      _release();
      if (client.mounted) client._dockChanged();
    });
  }

  void dispose() {
    _disposed=true;
    _release();
    item.dispose();
    blocked.dispose();
  }
}

extension _DockPage on _ClientState {
  void _dockChanged(){ if (mounted) setState((){}); }
  MaterialPageRoute<void> _playerRoute(_RoomScreen screen)=>MaterialPageRoute<void>(
      allowSnapshotting:screen.dock==null,
      builder:(_)=>_PlayerKeys(s.desktop,screen));
}

extension _DockRoom on _Playing {
  bool get _inApp=>widget.dock?.active==true;
  bool get _canDock=>widget.dock?.available==true && !leaving && !locked &&
      !floating && (session.stage==Stage.playing || session.stage==Stage.paused);
  bool get _dockOnBack=>_canDock && session.stage==Stage.playing && !_finished &&
      widget.s.library.preference('floatPlay')==true;

  int get _dockRevision=>widget.dock?.preferencesRevision??0;
  void _syncDock() {
    final host=widget.dock;
    if (host==null || !host.active || leaving || !mounted) return;
    setState((){host.preferencesRevision++;});
    _updateWindow();
    _flight.currentState?.configure();
  }

  void _prepareDock(){
    _hide?.cancel();
    _dropPress();
    _input.reset(brightness:true);
    _cinemaFocus.unfocus();
    if (full) unawaited(widget.s.screen?.leaveVideo(this));
    full=false;
    controls=false;
    locked=false;
    remoteGeneration++;
  }

  void _prepareRestore(){
    controls=true;
    remoteGeneration++;
  }

  Widget _dockedPlayer() {
    final dock=widget.dock!;
    final playing=session.stage==Stage.playing;
    final player=session.active;
    final failed=session.stage==Stage.failed;
    final status=session.stage==Stage.resolving || session.stage==Stage.buffering;
    final surface=ColoredBox(color:Colors.black,child:Stack(fit:StackFit.expand,children:[
      if (player!=null && !_onlySound)
        Transform.flip(flipX:mirror,child:widget.s.display(player,BoxFit.contain)),
      if (_onlySound) _audioPoster(),
      if (chat && widget.s.library.preference('pipChat')!=false)
        _FlightCanvas(key:_flight,family:widget.s.activeFont(true),covers:widget.s.covers,
          preferences:widget.s.library,running:playing || !_pauseFlights && session.stage==Stage.paused,
          floating:true,input:input.stream,size:font,areaLimit:1,speed:speed),
      if (status) const Center(child:AstraActivity()),
      if (failed) const Center(child:AstraText('播放失败',style:TextStyle(color:Colors.white))),
    ]));
    if (floating) return IgnorePointer(child:surface);
    return _MiniPlayer(
      revision:_dockRevision,library:widget.s.library,ratio:_roomPicture.pipRatio(_videoW,_videoH)/1000,
      label:room.name.isEmpty?room.title:room.name,playing:playing && !_finished,
      muted:muted,failed:failed,
      play:()=>unawaited(failed?_retry():_toggleMedia()),
      volume:()=>changeRemoteVolume(null,true),
      close:dock.close,restore:()=>unawaited(dock.restore()),child:IgnorePointer(child:surface),
    );
  }
}
