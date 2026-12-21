part of '../astra_presentation.dart';

/// The TV player starts full screen. The user's explicit layout choice
/// resizes the same video child, without reopening a source or a web page.
extension _TvReplayWindow on _Playing {
  bool get _showReplayShelf=>widget.s.televisionLayout && seekable && _tvWindowed &&
      !locked && !floating && !_inApp;
  bool get _onReplayShelf=>_showReplayShelf && _tvShelfFocus.hasFocus;

  void _tvPicture() {
    if (!mounted || leaving) return;
    _focusCommand++;
    _tvEpisodes.currentState?.cancelPendingFocus();
    if (_cinemaFocus.canRequestFocus) _cinemaFocus.requestFocus();
    _armHide();
  }

  void _toggleReplayLayout() {
    if (!mounted || leaving || !_front || !seekable || !widget.s.televisionLayout ||
        locked || floating || _inApp || ModalRoute.isCurrentOf(context)!=true) return;
    timeline.currentState?.cancel();
    final fromShelf=_tvShelfFocus.hasFocus;
    final fromButton=timeline.currentState?.fullscreenFocused==true;
    final owner=session.active,command=++_focusCommand;
    _updateView(() {
      _tvWindowed=!_tvWindowed;
      controls=true;
    });
    if (fromShelf) {
      _tvPicture();
      return;
    }
    if (fromButton) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || leaving || !_front || command!=_focusCommand || !controls ||
            locked || floating || _inApp || _onReplayShelf || _cinemaFocus.hasPrimaryFocus ||
            !identical(session.active,owner) || ModalRoute.isCurrentOf(context)!=true) return;
        timeline.currentState?.restoreFullscreen();
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    }
    _armHide();
  }

  void _restoreInlineAfterLoad(Decoder? owner,RoomId id) {
    final command=++_focusCommand;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || command!=_focusCommand || leaving || !_front || !_showReplayShelf ||
          !identical(session.active,owner) || room.id!=id ||
          ModalRoute.isCurrentOf(context)!=true || _cinemaFocus.hasFocus) return;
      _tvEpisodes.currentState?.focusPanel();
    });
  }

  bool _focusInlineParts() {
    if (!mounted || !_front || leaving || !_showReplayShelf ||
        _tvShelfFocus.context==null || ModalRoute.isCurrentOf(context)!=true) return false;
    _focusCommand++;
    final menu=_tvEpisodes.currentState;
    if (menu!=null && menu.focusPanel()) return true;
    if (_tvShelfStart.context!=null && _tvShelfStart.canRequestFocus) {
      _tvShelfStart.requestFocus();
      return true;
    }
    return false;
  }

  Future<void> _pickInlinePart(Room? item) async {
    if (!_showReplayShelf || leaving || !_front || _choosing || _episodeMenuBusy ||
        ModalRoute.isCurrentOf(context)!=true) return;
    if (item==null || identical(item,_episodeQueue.current)) {
      _toggleReplayLayout();
      return;
    }
    if (item.id==_archiveCreator?.id) {
      await archives();
      return;
    }
    if (!_loadedParts.any((part)=>identical(part,item))) return;
    // The old list is retired when an actual episode changes. Do not
    // leave focus on a row that will disappear during decoder handoff.
    _tvPicture();
    await switchTo(item,keepPaused:session.stage==Stage.paused);
  }

  Widget _tvReplayShelf(bool compact) {
    final info=session.info;
    final canList=!compact && _clipId==null && _loadedParts.length>1;
    final firstAction=_offersParts && !canList;
    final choose=_clipId!=null?'选择录制文件':_loadedParts.length<=1 &&
        (_loadedParts.isNotEmpty || info?.episodes==null) && _creatorReplays?'主播回放':'选择分集';
    return Focus(focusNode:_tvShelfFocus,skipTraversal:true,canRequestFocus:false,
      onFocusChange:(on) {
        if (!mounted || leaving) return;
        if (on) {
          _episodeIntent++;
        } else {
          _tvEpisodes.currentState?.cancelPendingFocus();
        }
        _updateView((){});
      },
      onKeyEvent:(_,event) {
        if (event is KeyUpEvent || event.synthesized) return KeyEventResult.ignored;
        if (event.logicalKey==LogicalKeyboardKey.arrowLeft &&
            (!canList || _tvEpisodes.currentState?._focusedIndex!=null)) {
          if (event is KeyDownEvent) _tvPicture();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child:Material(color:Theme.of(context).colorScheme.surface,
        child:canList
          ?_EpisodeMenu(widget.s.library,_episodeQueue,key:_tvEpisodes,
              video:info?.annotations!=null || info?.videoFiles!=null,creator:_archiveCreator,
              contentIds:info?.episodeContentIds??const {},series:info?.annotations?.chapter?.series,
              inlineSelection:_pickInlinePart)
          :SingleChildScrollView(primary:false,padding:const EdgeInsets.all(12),
            child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Text(room.title.isEmpty?room.name:room.title,maxLines:2,overflow:TextOverflow.ellipsis,
                  style:Theme.of(context).textTheme.titleMedium),
              if (room.name.isNotEmpty && room.name!=room.title)
                Text(room.name,maxLines:1,overflow:TextOverflow.ellipsis),
              const SizedBox(height:10),
              _TvRow(firstAction?choose:'全屏',firstAction?_selectEpisode:_toggleReplayLayout,
                  icon:firstAction?AstraIcons.episodes:AstraIcons.full,translate:true,focus:_tvShelfStart),
              if (firstAction)
                _TvRow('全屏',_toggleReplayLayout,icon:AstraIcons.full,translate:true),
              if (liveParent!=null) _TvRow('返回直播',toLive,icon:AstraIcons.play,translate:true),
            ]))),
    );
  }

  Widget _televisionReplay()=>LayoutBuilder(builder:(ctx,box) {
    final stacked=box.maxWidth<620 && box.maxHeight>=366;
    final available=stacked?box.maxHeight:box.maxWidth;
    final panel=stacked?math.min(available*.46,300.0):
        math.min(available*.48,(available*.34).clamp(294.0,510.0).toDouble());
    final height=stacked?panel:box.maxHeight;
    final short=height<150+MediaQuery.textScalerOf(ctx).scale(17)*4;
    return Flex(direction:stacked?Axis.vertical:Axis.horizontal,children:[
      Expanded(child:video(true)),
      if (_showReplayShelf)
        SizedBox(width:stacked?box.maxWidth:panel,height:height,child:_tvReplayShelf(short)),
    ]);
  });
}
