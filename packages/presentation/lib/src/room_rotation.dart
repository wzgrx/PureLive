part of '../astra_presentation.dart';

Future<void> _playPage(BuildContext context,Services s,_RoomOpen open,Iterable<Room> rows,
    {bool quick=false}) async {
  final defaults=RotationPlan.saved(s.library);
  final available=PageChannels(rows,timed:true,shuffled:false);
  if(available.length<2) {
    notice(context,'本页至少需要两个可播放的直播间');
    return;
  }
  final mode=quick?(defaults.shuffled?1:0):await _systemChoice(context,s.televisionLayout,
      '本页轮播与换台 · ${available.length} 间',const ['顺序轮播','随机轮播','顺序换台','随机换台'],
      selected:defaults.shuffled?1:0,
      info:'轮播每 ${defaults.seconds} 秒切换。换台仅在下播或重试失败时切换。仅本次有效，不覆盖轮播列表。');
  if(mode==null || !context.mounted) return;
  final page=mode==0?available:PageChannels(available,timed:mode<2,shuffled:mode.isOdd);
  await open(page.first,origin:page);
}

Widget _pagePlayback(BuildContext context,Services s,_RoomOpen open,Iterable<Room> Function() rows) =>
    IconButton(tooltip:'本页轮播与换台 · 长按一键轮播',icon:const Icon(AstraIcons.switchRoom),
        onPressed:()=>_playPage(context,s,open,rows()),
        onLongPress:()=>_playPage(context,s,open,rows(),quick:true));

extension _RotationPlayback on _Playing {
  (RoomId,RotationPhase) _rotationSample() {
    final id=room.id;
    if(!mounted || leaving || !_front || _minimized || _inApp ||
        session.systemPausing || session.pausedByWindow) return (id,RotationPhase.suspended);
    if(locked || floating || _choosing || _editingRotation || dragging ||
        _needsSilence || _activeTool!=null || !_rotationVisible ||
        _deadline?.isAfter(DateTime.now())==false) {
      return (id,RotationPhase.held);
    }
    return (id,switch(session.stage) {
      Stage.playing when session.active!=null=>RotationPhase.playing,
      Stage.failed=>RotationPhase.failed,
      _=>RotationPhase.suspended,
    });
  }

  void _endRotation([RotationEnd? reason]) {
    _rotation?.cancel();
    _rotation=null;
    _advance.reset();
    if(!mounted || leaving) return;
    _updateView(() {});
    if(reason!=null) {
      notice(context,ClientWords.of(context,switch(reason) {
        RotationEnd.insufficient=>'轮播至少需要两个直播间',
        RotationEnd.allFailed=>'本轮房间均未能播放，已停止轮播',
        RotationEnd.unavailable=>'读取房间列表失败，已停止轮播',
      }));
    } else {
      _advance.observe(session);
    }
  }

  void _startRotation(RotationPlan plan,{Room? first}) {
    if(!mounted || leaving) return;
    final store=widget.s.library;
    final sessionRotation=RoomRotation(plan,
      read:()=>plan.resolve(store),sample:_rotationSample,
      playing:()=>session.stage==Stage.playing?session.room:null,
      open:(next)=>unawaited(switchTo(next,rotating:true)),
      finish:_endRotation);
    final List<Room> queue;
    try { queue=sessionRotation.choices(); }
    catch (_) { _endRotation(RotationEnd.unavailable);return; }
    if(queue.length<2) {
      _endRotation(RotationEnd.insufficient);
      return;
    }
    final start=queue.where((row)=>sessionRotation.sameChannel(row,first??room)).firstOrNull??queue.first;
    if(first!=null && !sessionRotation.sameChannel(start,first)) {
      notice(context,ClientWords.of(context,'记录已变化，请重新确认'));
      return;
    }
    _advance.usePage(null);
    _advance.reset();
    _rotation?.cancel();
    _updateView(() {
      _rotation=sessionRotation;
      _relatedOrder=plan.linked?queue:null;
    });
    if(sessionRotation.sameChannel(start,room)) {
      sessionRotation.observe();
    } else {
      unawaited(switchTo(start,rotating:true));
    }
  }

  void _toggleRotation({Room? first}) {
    if(_rotation!=null) { _endRotation();return; }
    _startRotation(RotationPlan.saved(widget.s.library),first:first);
  }

  Future<void> _switchSettings() async {
    final before=_rotation;
    _editingRotation=true;
    before?.observe();
    // Merely viewing settings must not restart an exhausted search.
    try {
      final page=_advance.page??before?.plan.page;
      await _autoSettings(context,widget.s,page:page,onStopPage:() {
        if(!mounted || leaving || page==null) return;
        if(_rotation?.plan.page==page) _endRotation();
        if(_advance.page==page) {
          _advance.usePage(null);
          _updateView(() {});
        }
      });
    } finally {
      _editingRotation=false;
      if(mounted && !leaving) {
        if(before!=null && identical(before,_rotation) && !before.plan.linked) {
          final source=before.plan.page;
          final updated=source==null?RotationPlan.saved(widget.s.library):RotationPlan.forPage(widget.s.library,source);
          if(before.plan.seconds!=updated.seconds || before.plan.shuffled!=updated.shuffled) {
            _startRotation(updated);
          } else {
            _recheckRotation();
          }
        }
        _rotation?.observe();
        if(_rotation==null) _advance.observe(session);
      }
    }
  }

  void _recheckRotation() {
    final rotation=_rotation;
    if(rotation==null || !mounted || leaving) return;
    try {
      if(rotation.choices().length<2) _endRotation(RotationEnd.insufficient);
    } catch (_) { _endRotation(RotationEnd.unavailable); }
  }

  void _applyRelated(_RelatedOrigin? group) {
    if(group==null || !mounted || leaving) return;
    _relatedOrder=group.rooms;
    if(group.stop) {
      if(_rotation?.plan.linked==true) _endRotation();
    } else if(group.plan case final plan?) {
      _startRotation(plan);
    }
  }

  void _manualRotationTarget(Room next) {
    final page=_advance.page;
    if(page!=null && (!PageChannels.playable(next) || !page.includes(next))) _advance.usePage(null);
    final rotation=_rotation;
    if(rotation==null) return;
    // A manual pick inside the session becomes the new starting point.
    // A deliberate trip outside it (including archives) must not bounce back.
    try {
      if(RotationPlan.eligible(next) && rotation.choices().any((row)=>rotation.sameChannel(row,next))) {
        rotation.manualChoice();
        return;
      }
    } catch (_) { /* Drop only this session if its source is unavailable. */ }
    rotation.cancel();
    _rotation=null;
  }
}
