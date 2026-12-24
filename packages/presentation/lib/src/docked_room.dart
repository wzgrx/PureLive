part of '../astra_presentation.dart';

/// The same keyed room is moved between a page and the app's floating layer.
/// The two destinations change synchronously, within one Flutter frame.
final class _RoomDock extends NavigatorObserver {
  _RoomDock(this.client);
  final _ClientState client;
  final item=ValueNotifier<_RoomScreen?>(null);
  final blocked=ValueNotifier(false);
  Route<dynamic>? _top;
  int _routeRevision=0;
  Decoder? _textured;
  bool _disposed=false,_moving=false,_held=false;
  int preferencesRevision=0;
  bool get active=>item.value!=null;
  bool get available=>!_disposed && !client.tv && client.s.desktop==null &&
      const {'android','ios'}.contains(client.s.operatingSystem);
  bool get ready=>active && !_moving && _top is! PopupRoute && !_disposed;
  _WallpaperHandoff get _pool=>_handoff(client.s);

  void _useTexture(Decoder? output) {
    if (output==null || identical(_textured,output)) return;
    if (output case final DirectVideoOutput direct) {
      _textured=output;
      unawaited(direct.useTexture().catchError((Object _){
        if (identical(_textured,output)) _textured=null;
      }));
    }
  }

  @override
  void didChangeTop(Route<dynamic> topRoute,Route<dynamic>? previousTopRoute) {
    _routeRevision++;
    _top=topRoute;
    _TvEditor.of(client.s).routeChanged(topRoute);
    if (!_disposed && topRoute is PopupRoute && !blocked.value &&
        WidgetsBinding.instance.schedulerPhase==SchedulerPhase.idle) {
      blocked.value=true;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_disposed && _top==topRoute) {
        blocked.value=topRoute is PopupRoute;
        client._appleKeys.currentState?._afterFocus();
        if (topRoute.isFirst && client.mounted) {
          client._showDeferredFollows();
          client._scheduleUpdate();
        }
        if(!blocked.value && client.mounted) client._inbox.ready();
      }
    });
  }

  Widget host(Widget navigator) => ValueListenableBuilder(valueListenable:item,
      child:RepaintBoundary(child:navigator),
      builder:(_,screen,child)=>Stack(fit:StackFit.expand,children:[
        child!,
        if (screen!=null) ValueListenableBuilder(valueListenable:blocked,child:screen,
          builder:(_,hidden,player)=>TickerMode(enabled:!hidden,
            child:ExcludeFocus(excluding:hidden,child:IgnorePointer(ignoring:hidden,
              child:ExcludeSemantics(excluding:hidden,
                child:Opacity(opacity:hidden?0:1,child:player)))))),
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
      final nav=navigator;
      if (_disposed || nav==null || !nav.mounted || !from.mounted || !route.isCurrent ||
          route.navigator!=nav || from.leaving || !available ||
          !identical(client.playback.currentState,from)) {
        _moving=false;
        if(!_disposed && client.mounted) client._inbox.ready();
        return;
      }
      final heldBefore=_held;
      try {
        from._prepareDock();
        _useTexture(from.session.active);
        // Retain exclusive playback across removal of the original route.
        if (!_held) {
          _held=true;
          unawaited(_pool.hold());
        }
        item.value=from.widget;
        from._rotation?.observe();
        if (from.widget.s.operatingSystem=='ios') from._updateWindow();
        nav.removeRoute(route);
      } catch (_) {
        item.value=null;
        _textured=null;
        if (!heldBefore) _release();
        _moving=false;
        if (!_disposed && client.mounted) client._inbox.ready();
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _moving=false;
        if(!_disposed && client.mounted) client._inbox.ready();
        if (!_disposed && active && client.mounted) client._dockChanged();
      });
    });
  }

  Future<void> restore({Room? next,Iterable<Room>? origin,ValueChanged<VideoChapter>? onVideoEnded}) async {
    final current=client.playback.currentState;
    final nav=navigator;
    if (!ready || current==null || !current.mounted || current.leaving ||
        current.floating || nav==null || !nav.mounted || client.pushing) return;
    final screen=item.value!;
    _moving=true;
    client.pushing=true;
    _textured=null;
    try {
      current._prepareRestore();
      final different=next!=null && (next.hasVideoPosition || next.id!=current.room.id || next.chatRoom!=current.room.chatRoom ||
          next.timeshift?.start!=current.room.timeshift?.start || current._newBroadcast(next));
      final target=next??current.room;
      if(next!=null) current._relatedOrder=origin is _RelatedOrigin?origin.rooms:null;
      final restored=different || origin is PageChannels?_RoomScreen(client.s,target,origin:List<Room>.unmodifiable(origin??const <Room>[]),
          related:origin is _RelatedOrigin,onVideoEnded:onVideoEnded,
          refreshFollows:client.refresh,followUpdates:client._followUpdates,dock:this,key:client.playback):screen;
      final route=client._playerRoute(restored);
      final finished=nav.push<void>(route);
      item.value=null;
      if (!different && current.widget.s.operatingSystem=='ios') current._updateWindow();
      if(next!=null && (origin is PageChannels || current._rotation?.plan.page!=null || current._advance.page!=null)) {
        current._rotation?.cancel();
        current._rotation=null;
        current._advance.usePage(origin is PageChannels && !origin.timed?origin:null);
      }
      if (different) unawaited(current.switchTo(target));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_disposed) return;
        _moving=false;
        if(client.mounted) client._inbox.ready();
        if (current.mounted && route.isCurrent) {
          if(origin is _RelatedOrigin && current.room.id==target.id) current._applyRelated(origin);
          if(origin is PageChannels && origin.timed && current.room.id==target.id) {
            current._startRotation(RotationPlan.forPage(client.s.library,origin));
          }
          current._rotation?.observe();
          current._cinemaFocus.requestFocus();
          current._reveal();
        }
      });
      await finished;
      await route.completed;
    } finally {
      if (!_disposed) {
        _moving=false;
        client.pushing=false;
        if (!active) _release();
        if (client.mounted) {
          client._inbox.ready();
          client._dockChanged();
        }
      }
    }
  }

  void close() {
    if (!active || _disposed || _moving) return;
    _moving=true;
    _textured=null;
    final current=client.playback.currentState;
    if (current!=null) current.leaving=true;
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
    _TvEditor.of(client.s).routeChanged(null);
    _top=null;
    _textured=null;
    _release();
    item.dispose();
    blocked.dispose();
  }
}

final class _PlayerRoute extends MaterialPageRoute<void> {
  _PlayerRoute({required super.builder,required this.android,required super.settings})
      :super(allowSnapshotting:false);
  final bool android;

  @override
  Widget buildTransitions(BuildContext context,Animation<double> animation,
      Animation<double> secondaryAnimation,Widget child) {
    // iOS installs its interactive back recognizer in the transition
    // builder itself. Keep the native wrapper before the gesture begins.
    if (!android) {
      return super.buildTransitions(context,animation,secondaryAnimation,child);
    }
    return _WallpaperPages.page(this,context,animation,secondaryAnimation,child);
  }
}

extension _DockPage on _ClientState {
  void _dockChanged(){
    if (!mounted) return;
    if (_deferredFollows && !_libraryCovered) {
      _showDeferredFollows();
    } else {
      _updateView((){});
    }
  }
  MaterialPageRoute<void> _playerRoute(_RoomScreen screen)=>_PlayerRoute(
      // A live texture / native video plane may be absent from a route
      // snapshot, and alpha/scale page transitions expose wallpaper behind it.
      settings:RouteSettings(name:screen.initial.finitePlayback?'/archive_player':'/live_play'),
      android:s.operatingSystem=='android' && !s.televisionLayout,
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
    _updateView((){host.preferencesRevision++;});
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
    _forgetMirrorReturn();
    remoteGeneration++;
  }

  void _prepareRestore(){
    _forgetMirrorReturn();
    controls=true;
    remoteGeneration++;
  }

  Widget _dockedPlayer() {
    final dock=widget.dock!;
    final playing=session.stage==Stage.playing;
    final player=session.active;
    dock._useTexture(player);
    final failed=session.stage==Stage.failed;
    final status=session.stage==Stage.resolving || session.stage==Stage.buffering;
    final display=player!=null && !_onlySound ? widget.s.display(player,BoxFit.contain) : null;
    final surface=ColoredBox(color:Colors.black,child:Stack(fit:StackFit.expand,children:[
      if (display!=null)
        mirror ? Transform.flip(flipX:true,child:display) : display,
      if (_onlySound) _audioPoster(),
      if (_overlayRelay==null && chat && !failed && session.stage!=Stage.resolving && widget.s.library.preference('pipChat')!=false)
        _FlightCanvas(key:_flight,family:widget.s.activeFont(true),covers:widget.s.covers,
          streamer:room.name,showNames:showNames,showGifts:_gifts.fly,
              localWhenPaused:session.stage==Stage.paused,
          preferences:widget.s.library,
          running:(playing && !_finished) || (_videoText==null && !_pauseFlights && session.stage==Stage.paused),
          floating:true,input:input.stream,size:font,areaLimit:1,speed:speed),
      if (status) const Center(child:AstraActivity()),
      if (failed) const Center(child:AstraText('播放失败',style:TextStyle(color:Colors.white))),
    ]));
    if (floating) return IgnorePointer(child:surface);
    return _MiniPlayer(
      revision:_dockRevision,placed:this._publishPlayback,library:widget.s.library,ratio:_roomPicture.pipRatio(_videoW,_videoH)/1000,
      label:room.name.isEmpty?room.title:room.name,playing:playing && !_finished,
      muted:muted,failed:failed,
      play:()=>unawaited(failed?_retry():_toggleMedia()),
      volume:()=>unawaited(changeRemoteVolume(null,true)),
      close:dock.close,restore:()=>unawaited(dock.restore()),child:IgnorePointer(child:surface),
    );
  }
}
