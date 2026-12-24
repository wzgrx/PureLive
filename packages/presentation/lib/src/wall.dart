part of '../astra_presentation.dart';

enum _WallPanel { rotation, failure }

enum _CommentScope {
  none('未开启'),active('仅选中画面'),audible('跟随出声画面'),all('全部画面'),custom('逐格设置');
  const _CommentScope(this.label);
  final String label;
}

// Rebuilding the sheet for keyboard insets, slider changes or a player
// notification must not rescan every followed room. Never reuse matches
// after sorting, refreshing a source or changing the viewer.
final class _WallSearch<T extends Object> {
  _WallSearch(this._room);
  final Room Function(T) _room;
  List<T>? _source;
  late List<T> _visible;
  final _words=<T,String>{};
  String _query='';

  String _index(T item) {
    final room=_room(item);
    return [room.name,room.title,room.id.key,room.id.source,room.id.value]
        .join('\u0000').toLowerCase();
  }

  List<T> filter(List<T> source,String query) {
    if (!identical(source,_source)) {
      _words.clear();
      _source=source;
      _query='';
      _visible=source;
    }
    if (query==_query) return _visible;
    final base=query.startsWith(_query)?_visible:source;
    _visible=query.isEmpty?source:[
      for (final item in base)
        if (_words.putIfAbsent(item,()=>_index(item)).contains(query)) item,
    ];
    _query=query;
    return _visible;
  }
}

// A history entry and a current programme may have the same room key but
// different titles, covers and occurrences. Keep each source independent.
final class _WallChannels {
  _WallChannels(Iterable<Room> sorted) {
    for (final room in sorted) {
      byKey.putIfAbsent(room.id.key,()=>room);
    }
    keys=byKey.keys.toList(growable:false);
  }

  final byKey=<String,Room>{};
  late final List<String> keys;
  late final _search=_WallSearch<String>((key)=>byKey[key]!);
  List<String> matching(String query) => _search.filter(keys,query);
}

class _Wall extends StatefulWidget {
  const _Wall(this.services);
  final Services services;
  @override
  State<_Wall> createState() => _WallState();
}

class _WallState extends State<_Wall> with _ResumePlaybackChecks<_Wall>,_ViewUpdates<_Wall> {
  @override
  void resumePlaybackChecks() {
    _rotationEpoch++;
    if(!_inMenu) _observe();
  }

  Services get s => widget.services;
  Library get store => s.library;
  final _advances = <String,AutoAdvance>{};
  Timer? _wallChecks;
  bool _checkingWall = false;
  final _chat = <String,_RoomComments>{};
  // Scope and cell switches are independent. Following audio or selection
  // must not open a cell that was explicitly disabled, even after a swap.
  final _mutedChatSlots=<int>{};
  late _WallInk? _ink=_WallInk.read(store.preference(_inkKey));
  bool _wallChatEnabled=false;
  _CommentScope _chatRange=_CommentScope.active;
  _CommentScope get _scope=>_wallChatEnabled?_chatRange:_CommentScope.none;
  set _scope(_CommentScope value) {
    _wallChatEnabled=value!=_CommentScope.none;
    if (_wallChatEnabled) _chatRange=value;
  }

  bool _cellChatEnabled(String key) {
    final slot=selection.slots.indexOf(key);
    return _wallChatEnabled && slot>=0 && !_mutedChatSlots.contains(slot);
  }

  bool _commentsFor(String key) {
    if (!_cellChatEnabled(key)) return false;
    return switch (_chatRange) {
      _CommentScope.none=>false,
      _CommentScope.active=>key==selected,
      _CommentScope.audible=>selection.sound>=0 && mixer.level(key)>0 &&
          (mix || selection.slots[selection.sound]==key),
      _CommentScope.all || _CommentScope.custom=>true,
    };
  }

  void _setSlotChat(String id,bool active) {
    final target=selection.slots.indexOf(id);
    if (target<0 || target>=selection.count) return;
    if (active) {
      _mutedChatSlots.remove(target);
      _wallChatEnabled=true;
    } else {
      _mutedChatSlots.add(target);
    }
  }
  int? _mixTranslationSlot, _mutedTranslationSlot;
  TranslationHost get _tr => _translationFor(s);
  // Slot IDs own the decoder even when a short link resolves to a
  // different channel. Captions and history use the resolved room ID.
  Room? _captionRoom(String? key) =>
      key == null ? null : mixer[key]?.room ?? rooms[key];
  final _observedInputs = <String, ({Room room, Decoder? decoder})>{};
  final _captionRevisions = <int, int>{};

  void _invalidateCaptionChoice(int slot) {
    _captionRevisions[slot] = (_captionRevisions[slot] ?? 0) + 1;
    if (_mutedTranslationSlot == slot) _mutedTranslationSlot = null;
    if (_mixTranslationSlot == slot) _mixTranslationSlot = null;
  }
  StreamSubscription<int?>? _leaseChanges;
  int? _captionSlot;

  void _watchCaptionSlot() {
    unawaited(_leaseChanges?.cancel());
    _leaseChanges = null;
    final host = _tr;
    if (!host.activeListenable.value) {
      _captionSlot = null;
      return;
    }
    _captionSlot = host.activeMultiViewLeaseSlot;
    // A debounced handoff can complete without a mixer rebuild. Rebuild the
    // badge only for slot changes. Only the owner subscribes to caption text.
    _leaseChanges = host.changes
        .map((_) => host.activeMultiViewLeaseSlot)
        .distinct()
        .listen((slot) {
      if (!mounted || _closingWall || _captionSlot == slot) return;
      _updateView(() => _captionSlot = slot);
    });
  }

  // A retained decoder can still be present while paused, interrupted,
  // reconnecting or minimized. It must not authorize a new audio tap.
  Decoder? _captionDecoder(String? key) {
    if (key == null || _silence) return null;
    final session = mixer[key];
    if (session == null || session.stage != Stage.playing ||
        session.pausedByWindow || session.systemPausing) return null;
    return session.active;
  }

  int? get _audibleSource {
    if (_slotAudible(selection.sound)) return selection.sound;
    if (mix) {
      for (var i = 0; i < selection.count; i++) {
        if (_slotAudible(i)) return i;
      }
    }
    return null;
  }

  void _syncMultiViewTranslationLease() {
    if (!mounted || _closingWall || !_tr.activeListenable.value) return;
    final audio = _audibleSource;
    // Consent is scoped to this continuous mute interval and room.
    if (audio != null) _mutedTranslationSlot = null;
    final pin = _mixTranslationSlot;
    if (!mix || pin != null && !_slotAudible(pin)) _mixTranslationSlot = null;
    final target = audio == null
        ? _mutedTranslationSlot : (mix ? _mixTranslationSlot : audio);
    final ready = target != null && target < selection.count &&
        _captionDecoder(selection.slots[target]) != null;
    _tr.updateMultiViewLease(
      soundSlot: ready || mix ? audio : null,
      visibleRooms: [
        for (int i = 0; i < selection.count; i++)
          _captionRoom(selection.slots[i]),
      ],
      visibleDecoders: [
        for (int i = 0; i < selection.count; i++)
          selection.slots[i] == null
              ? null
              : mixer[selection.slots[i]!]?.active,
      ],
      mixAudio: mix && audio != null,
      pinnedMixSlot: ready ? _mixTranslationSlot : null,
      explicitMutedSlot: ready ? _mutedTranslationSlot : null,
    );
  }

  void _onTranslationActiveChanged() {
    if (!mounted || _closingWall) return;
    _watchCaptionSlot();
    _updateView(() {});
    if (_tr.activeListenable.value) {
      _syncMultiViewTranslationLease();
    } else {
      _mutedTranslationSlot = null;
      _mixTranslationSlot = null;
      _tr.updateMultiViewLease(
        soundSlot: null,
        visibleRooms: const [],
        mixAudio: false,
      );
    }
  }
  Future<void> _openWallTranscript(String roomKey) async {
    if (_tv) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680, maxHeight: 620),
            child: _RoomTranscriptPane(
              services: s,
              roomKey: roomKey,
              onBack: () => Navigator.pop(ctx),
            ),
          ),
        ),
      );
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) => SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.72,
        child: _RoomTranscriptPane(
          services: s,
          roomKey: roomKey,
          onBack: () => Navigator.pop(sheetCtx),
        ),
      ),
    );
  }

  Future<void> _openWallControlSheet(String slotKey) async {
    if (_tv) {
      await _openTvTranslationMenu(context, s);
      if (mounted && !_closingWall) _syncMultiViewTranslationLease();
      return;
    }
    await _openTranslationControlSheet(
      context,
      s,
      roomKey: slotKey,
      locked: true,
      lateral: MediaQuery.sizeOf(context).width >= 600,
      onEnterPositionEdit: () {
        if (mounted) notice(context, '多画面模式自动采用窗格底部安全区，无需手动拖拽位置');
      },
      onOpenTranscript: () => unawaited(_openWallTranscript(slotKey)),
      onChanged: () {
        if (mounted) sync();
      },
    );
  }

  // The highlighted tile edits a room. Transcript and retry actions
  // belong to the speech owner even when the selection is elsewhere.
  String? get _translationRoom {
    final slot = _tr.activeMultiViewLeaseSlot;
    if (slot != null && slot >= 0 && slot < selection.count) {
      final key = _captionRoom(selection.slots[slot])?.id.key;
      if (key != null && key == _tr.activeMultiViewLease?.roomId) return key;
    }
    final target = !_hasSound ? _mutedTranslationSlot
        : (mix ? _mixTranslationSlot : _audibleSource);
    final key = target == null || target >= selection.count ? selected : selection.slots[target];
    return _captionRoom(key)?.id.key;
  }

  Future<void> _openWallTranslation() async {
    final slotKey = _translationRoom;
    final revisions = Map<int, int>.of(_captionRevisions);
    final audible = _hasSound;
    final before = selection;
    String label(String key, [int? slot]) => slot == null
        ? ClientWords.of(context, key)
        : ClientWords.of(context, key, args: {'index': slot + 1});
    bool current([int? slot]) => mounted && !_closingWall &&
        identical(selection, before) && audible == _hasSound &&
        (slot == null || revisions[slot] == _captionRevisions[slot]);
    if (mix && audible) {
      final slots = [
        for (int i = 0; i < selection.count; i++)
          if (_slotAudible(i)) i,
      ];
      final enabled = _tr.preferences.enabled;
      final pin = slots.indexOf(_mixTranslationSlot ?? -1);
      final picked = await _systemChoice(context, _tv, label('请选择一个窗格作为翻译声源。'), [
        label('实时字幕与翻译'),
        label('暂停混音翻译'),
        if (enabled) label('关闭实时翻译'),
        for (final i in slots)
          label('第 {index} 格', i) + ' · ' + (_captionRoom(selection.slots[i])?.name ?? ''),
      ], selected: pin < 0 ? -1 : pin + (enabled ? 3 : 2));
      if (picked == null || !current() || !mix) return;
      if (picked == 0) {
        final owner = _translationRoom;
        if (owner != null) {
          await _openWallControlSheet(owner);
        } else if (_tv) {
          await _openTvTranslationMenu(context, s);
        } else {
          await _openTranslationSettings(context, s);
        }
        return;
      }
      if (enabled && picked == 2) {
        setState(() => _mixTranslationSlot = null);
        await _tr.setSessionEnabled(false);
        return;
      }
      final selectedSlot = picked == 1 ? null : slots[picked - (enabled ? 3 : 2)];
      if (selectedSlot != null && (!current(selectedSlot) || !_slotAudible(selectedSlot))) return;
      setState(() => _mixTranslationSlot = selectedSlot);
      if (_mixTranslationSlot != null && !_tr.preferences.enabled) {
        await _tr.setSessionEnabled(true);
      }
      if (current()) _syncMultiViewTranslationLease();
      return;
    }
    if (!audible && selected != null) {
      final confirm = await _systemChoice(
        context,
        _tv,
        label('静音时仅翻译第 {index} 格？', selection.active),
        [label('暂停'), label('仅翻译第 {index} 格', selection.active), label('实时字幕与翻译')],
      );
      if (confirm == null || !current(before.active)) return;
      if (confirm == 0) {
        setState(() => _mutedTranslationSlot = null);
        _syncMultiViewTranslationLease();
      } else if (confirm == 1) {
        setState(() => _mutedTranslationSlot = selection.active);
        if (!_tr.preferences.enabled) {
          await _tr.setSessionEnabled(true);
        }
        if (current()) _syncMultiViewTranslationLease();
      } else if (confirm == 2) {
        final room = _translationRoom;
        if (room != null) await _openWallControlSheet(room);
      }
      return;
    }
    if (slotKey == null) {
      if (_tv) {
        await _openTvTranslationMenu(context, s);
      } else {
        await _openTranslationSettings(context, s);
      }
      return;
    }
    await _openWallControlSheet(slotKey);
  }
  final _slotFits=<int,BoxFit>{};
  Timer? _memoryWrite;
  Object? _wallSnapshot;
  bool _wallLoaded=false;
  final _parkedSlots=<int,Room>{};
  String? _savedWideLayout;
  bool _pendingWall=false,_closingWall=false,_warnedMemory=false;
  final _pressed = <int>{};
  bool _hoverBar = false, _immersive = false;
  int? _focusedSlot;
  int _focusRevision=0;
  bool _inMenu=false;
  final _tools=FocusNode(debugLabel:'多画面工具');
  late final bool _tv = s.televisionLayout;
  int get _limit {
    if(s.wallLimit<4) return 2;
    if(_tv || s.wallLimit<6) return 4;
    return s.wallLimit<9?6:9;
  }
  String get _planKey=>_tv?'tvWallPlan':'wallPlan';
  late WallPlan _plan=WallPlan.read(store.preference(_planKey));
  late bool _autoHide = store.preference('multiviewAutoHideControls') == true;
  static const _corners = {
    'topLeft':(Alignment.topLeft,'左上角'), 'topRight':(Alignment.topRight,'右上角'),
    'bottomLeft':(Alignment.bottomLeft,'左下角'), 'bottomRight':(Alignment.bottomRight,'右下角'),
  };
  late String _corner = _corners.containsKey(store.preference('multiviewControlsCorner'))
      ? store.preference('multiviewControlsCorner') as String : 'topLeft';

  void _updateComments(Set<String> keys) {
    if (_pauseChat || _stoppingWall || !_onPicture(store)) {
      for (final c in _chat.values) { c.dispose(); }
      _chat.clear();
      return;
    }
    for (final key in _chat.keys.toList()) {
      final session=mixer[key];
      // A stopped or replaced decoder does not own a live chat. Keep a
      // paused decoder's feed only when comments may still be displayed.
      if (!keys.contains(key) || !_commentsFor(key) || session==null ||
          session.stage==Stage.failed || session.stage==Stage.paused && session.active==null ||
          session.room?.chatRoom!=_chat[key]?.id) {
        _chat.remove(key)?.dispose();
      }
    }
    for (final key in keys) {
      if (!_commentsFor(key) || mixer[key]?.stage != Stage.playing) continue;
      final current=mixer[key]?.room ?? rooms[key]!;
      final id=current.chatRoom;
      final source=current.roomRecording?null:s.chat[id.source];
      final target=source?.addressFor(current);
      final prior=_chat[key];
      if (prior!=null && (source==null || prior.id!=id || prior.target!=target)) {
        _chat.remove(key)?.dispose();
      }
      if (source!=null) {
        final comments=_chat.putIfAbsent(key,()=>_RoomComments(id,store,target,s.catalog.profileChanges));
        comments.session.attach(id,source,target:target,started:current.started,
            occurrence:current.streamOccurrence,carousel:current.listingNotice==ListingNotice.carousel);
      }
    }
  }

  DisplayLink? _link;
  bool _projecting=false, _changingOutput=false;
  String? _outputNotice,_linkedScreen;
  int _connection=0;

  void _sendSelection() {
    if (!_projecting) return;
    final id = selected;
    final session = id == null ? null : mixer[id];
    final lines = session?.info?.lines;
    final index = session?.selected ?? -1;
    final playable = session?.stage == Stage.playing || session?.stage == Stage.paused;
    final line = playable && session?.sourceAudioOnly!=true && lines != null &&
        index >= 0 && index < lines.length ? lines[index] : null;
    _link?.select(line,paused:session?.stage == Stage.paused,fit:_fitFor(selection.active).name);
  }

  Future<void> _project({bool choose=false}) async {
    final link = _link;
    if (_changingOutput || link == null || !mounted || _closingWall) return;
    _changingOutput = true;
    try {
      if (_projecting && !choose) {
        _connection++;
        setState(() { _projecting=false; _linkedScreen=null; });
        await link.disconnect();
        return;
      }
      final options = link.screens();
      final remembered = store.preference('multiviewProjectionDisplay');
      final previous = options.where((d)=>d.id==remembered && !d.current).firstOrNull;
      if (options.where((d)=>!d.current).isEmpty) {
        notice(context,ClientWords.of(context,'请连接另一台扩展显示器后重试'));
        return;
      }
      String? key = previous?.id;
      if (choose || key == null) {
        key = await showDialog<String>(context:context,builder:(ctx) => SimpleDialog(
          title:const AstraText('将选中画面联动到'),
          children:[
            for (final screen in options)
              ListTile(
                enabled:!screen.current,
                selected:screen.id == remembered,
                title:Text(screen.label),
                subtitle:AstraText(screen.current?'当前窗口所在屏幕':
                    screen.id==remembered?'上次使用的屏幕':'播放选中画面，声音保留在本窗口'),
                leading:Icon(screen.current?AstraIcons.displaysActive:AstraIcons.displays),
                onTap:screen.current?null:() => Navigator.pop(ctx,screen.id),
              ),
            if (previous==null && remembered!=null && remembered!='unset')
              const Padding(padding:EdgeInsets.all(16),child:AstraText('上次的显示器已断开或正在使用，请重新选择。')),
            SimpleDialogOption(onPressed:() => Navigator.pop(ctx),child:const AstraText('取消')),
          ],
        ));
        if (!mounted || key == null) return;
      }
      // A monitor may disappear, or the main window can move while its
      // picker is open. Verify before retiring a still-working companion.
      if (!link.screens().any((screen)=>screen.id==key && !screen.current)) {
        notice(context,ClientWords.of(context,'请重新选择另一台显示器'));
        return;
      }
      if (_projecting && _linkedScreen==key) return;
      final ticket = ++_connection;
      if (_projecting) {
        setState(() { _projecting=false; _linkedScreen=null; });
        await link.disconnect();
        if (!mounted || ticket != _connection) return;
      }
      await link.connect(key,(reason) {
        if (!mounted || ticket != _connection) return;
        _connection++;
        setState((){
          _projecting=false;
          _linkedScreen=null;
          _outputNotice=reason??'扩展屏幕已断开';
          hidden=false;
        });
        wake();
      });
      if (!mounted || ticket != _connection) return;
      setState(() { _projecting=true; _linkedScreen=key; _outputNotice=null; });
      _sendSelection();
      // Saving the default display is optional. Failure must leave the
      // live connection controllable and must not overwrite a newer choice.
      if (remembered!=key) {
        const field='multiviewProjectionDisplay';
        try {
          if (!replacePreferenceGroup(store,{field:remembered},{field:key}) && mounted) {
            notice(context,ClientWords.of(context,'保存失败'));
          }
        } catch (_) {
          if (mounted) notice(context,ClientWords.of(context,'保存失败'));
        }
      }
    } catch (e) {
      if (!mounted) return;
      notice(context,ClientWords.of(context,e is Failure?e.description:'联动未启动，请检查显示器或重新选择'));
    } finally {
      _changingOutput = false;
      if (mounted) wake();
    }
  }

  Future<void> _displayMode() async {
    if(!mounted || ModalRoute.of(context)?.isCurrent!=true) return;
    _rotationEpoch++;
    var mode=_immersive?1:selection.full?2:0;
    const labels=['常规','沉浸','全屏'];
    hide?.cancel();
    final result=await _roomSheet<int>(context,StatefulBuilder(builder:(ctx,draw)=>
      SingleChildScrollView(padding:const EdgeInsets.all(16),child:Column(
        crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Row(children:[
            Expanded(child:AstraText('显示模式',style:Theme.of(ctx).textTheme.titleLarge)),
            IconButton(tooltip:ClientWords.of(ctx,'关闭'),onPressed:()=>Navigator.pop(ctx),icon:const Icon(Icons.close)),
          ]),
          Wrap(spacing:8,runSpacing:6,children:[
            for(final pair in labels.indexed)
              ChoiceChip(label:AstraText(pair.$2),selected:mode==pair.$1,onSelected:(_)=>draw(()=>mode=pair.$1)),
          ]),
          const SizedBox(height:12),
          AstraText(['同时显示选台区和画面','操作结束 3 秒后收起控件，轻触画面唤醒',
            _autoHide?'全屏播放，5 秒后收起工具栏':'全屏播放，保留工具栏'][mode]),
          OverflowBar(spacing:8,children:[
            TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
            FilledButton(onPressed:()=>Navigator.pop(ctx,mode),child:const AstraText('应用')),
          ]),
        ]))),width:396,label:ClientWords.of(context,'取消'));
    if(!mounted) return;
    if(result!=null) {
      _immersive=result==1;
      _hoverBar=false;
      change(selection.copy(full:result!=0));
    }
    wake();
  }

  void _toggleImmersive() {
    _immersive = !_immersive;
    change(selection.copy(full:_immersive));
  }


  StreamSubscription<WindowMode>? _desktopEvents;
  bool _pausedForWindow=false;
  void _desktopMode(WindowMode mode) {
    if (_closingWall || !mounted || (mode!=WindowMode.minimized && mode!=WindowMode.restored)) return;
    final pause=mode==WindowMode.minimized && store.preference('desktopPauseWhenMinimized')==true;
    if (pause==_pausedForWindow) return;
    if (pause) {
      hide?.cancel();
      _captionTimer?.cancel();
      _pressed.clear();
      _hoverBar=false;
    }
    _pausedForWindow=pause;
    _rotationEpoch++;
    _observe();
    if (!pause) wake();
  }

  AutoAdvance _makeAdvance(String identity) {
    var key = identity;
    late final AutoAdvance advance;
    advance = AutoAdvance(s.catalog,store,
      allowed:()=>mounted && !_closingWall && _mayReplace(selection.slots.indexOf(key)),
      canMove:()=>_wallReady && visible.contains(key) && !_typing(),
      occupied:(room)=>_occupiedKey(room)!=null,
      replace:(room) {
        if (!_wallReady || _advances[key]!=advance || _occupiedKey(room)!=null) return;
        final index=selection.slots.indexOf(key);
        if (!_mayReplace(index)) return;
        _applyTurn({index:room},transfer:(){
          _advances.remove(key);
          key=room.id.key;
          _advances[key]=advance;
        });
      },
      exhausted:() { if (mounted) notice(context,'本格没有可接替的在播房间'); },
    );
    return advance;
  }

  void _observe() => _observeWall(selectionChanged: false);

  void _observeWall({required bool selectionChanged}) {
    final keys = visible.toSet();
    _applyVisibility(keys);
    _updateComments(keys);
    _sendSelection();
    for (final key in _advances.keys.where((k) => !keys.contains(k)).toList()) {
      _advances.remove(key)?.dispose();
    }
    var inputsChanged = _observedInputs.length != keys.length;
    _observedInputs.removeWhere((k, _) => !keys.contains(k));
    for (final key in keys) {
      final session = mixer[key];
      final decoder = _captionDecoder(key);
      final room = _captionRoom(key);
      final previous = _observedInputs[key];
      if (room == null) {
        if (_observedInputs.remove(key) != null) inputsChanged = true;
      } else if (previous == null || !identical(previous.room, room) ||
          !identical(previous.decoder, decoder)) {
        final replaced = previous != null && (previous.room.id != room.id ||
            Mixer.changedProgramme(previous.room, room));
        if (replaced) _invalidateCaptionChoice(selection.slots.indexOf(key));
        _observedInputs[key] = (room: room, decoder: decoder);
        if (previous == null || replaced || !identical(previous.decoder, decoder)) {
          inputsChanged = true;
        }
      }
      if (session == null) continue;
      if (_mayReplace(selection.slots.indexOf(key))) {
        _advances.putIfAbsent(key,()=>_makeAdvance(key)).observe(session);
      } else {
        _advances.remove(key)?.dispose();
      }
    }
    if (selectionChanged || inputsChanged) _syncMultiViewTranslationLease();
  }

  late final Mixer mixer = Mixer(s.catalog, store, s.player, () {
    if (mounted && !_closingWall) {
      setState(() {});
      updateScreen();
      _observe();
    }
  }, software: s.software,maximum:_limit,retireDecoder:_handoff(s).retire);
  void updateScreen() => s.window.active(
    this,
    on: !_outside && !_silence && visible.any((id) => mixer[id]?.stage == Stage.playing),
    auto: false,
    awake: store.preference('keepOn') != false,
  );
  final rooms = <String, Room>{};
  final groups = <String, List<String>>{};
  late final _ordering=_WallOrdering(store);
  final _pool=<String,List<Room>>{};
  final _directories=<String,_WallChannels>{};
  late final _wallBack=_TvPaneBack(_leaveFullScreen);
  late ViewingSelection _selection;
  ViewingSelection get selection=>_selection;
  set selection(ViewingSelection value) {
    // Rotation and restore assign directly, bypassing change(). Neither
    // may transfer consent for a silent or mixed stream to a new room.
    bool replaced(int? slot) => slot != null && (slot < 0 ||
        slot >= value.count || slot >= _selection.count ||
        value.slots[slot] == null || value.slots[slot] != _selection.slots[slot]);
    if (replaced(_mutedTranslationSlot)) _mutedTranslationSlot = null;
    if (replaced(_mixTranslationSlot)) _mixTranslationSlot = null;
    _selection=value;
    if ((_focusedSlot??-1)>=value.count) _focusedSlot=null;
    _wallBack.canPopNotifier.value=!value.full;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _wallBack.bind(ModalRoute.of(context));
    Localizations.maybeLocaleOf(context);
    if (_popular!=null && !_popularCurrent) _invalidatePopular();
  }

  final focus = FocusNode(debugLabel: '多画面');
  Timer? hide, rotation, gainTimer,_captionTimer;
  bool _captionHidden=false;
  bool _publishedWall=false,_outside=false,_serviceUnavailable=false,_stoppingWall=false;
  ({String key,WatchSession session,Room room})? _wallAudioOwner;
  final _pictures=<ListeningOutput,_WallPicture>{};
  bool hidden = false;
  String? _mutedRoom;
  int fetch = 0;
  String? filter;
  StreamSubscription<String>? _wallProfiles;
  _WallDirectory? _popular;
  bool _loadingPopular=false,_popularFailed=false;
  bool get _popularCurrent=>_popular?.current==true;

  void _invalidatePopular() {
    _popular=null;
    _loadingPopular=false;
    _popularFailed=true;
    if (currentGroup=='热门') fetch++;
    group('热门',const []);
  }

  void _wallProfileChanged(String site) {
    if (!mounted || _closingWall) return;
    // A turn may include directory-only rooms without a status probe.
    _rotationEpoch++;
    if (_popular?.site.id==site && !_popularCurrent) setState(_invalidatePopular);
  }
  String currentGroup = '关注';
  late bool mix = store.preference('mixAudio') == true,
      labels = store.preference('wallLabels') != false,
      vertical = store.preference('wallVertical') == true,
      fill = store.preference('wallFill') == true;
  late int period = (store.preference('wallPeriod') as int? ?? 60).clamp(
    15,
    3600,
  );
  bool rotating = false;
  final _rotationRules=<int,WallRule>{};
  final _fixedSlots=<int>{};
  bool? _wallAutoOverride;
  int _rotationEpoch=0;
  AppLifecycleListener? _wallLifecycle;
  bool _checkingTurn=false,_turnWarned=false;
  double brightness = 1;
  String? get selected => selection.slots[selection.active];
  // A recording panel belongs to the cell that opened it. Changing focus
  // or audio is harmless, but replacing A with B and back retires the panel.
  final _recordRevisions=<int,int>{};
  bool Function() _recordBinding(int slot,String key,WatchSession session) {
    final revision=_recordRevisions[slot];
    return ()=>mounted && !_closingWall && slot>=0 && slot<selection.count &&
        _recordRevisions[slot]==revision && selection.slots[slot]==key &&
        identical(mixer[key],session);
  }

  // Capture the failed session as well as the slot. A long press must
  // not reconnect the replacement if rotation completed under the finger.
  VoidCallback? _retryTile(int slot,String key) {
    final session=mixer[key];
    if (session==null || session.stage!=Stage.failed) return null;
    final retryCurrent=_recordBinding(slot,key,session);
    return () {
      if (!retryCurrent() || _inMenu || _outside || ModalRoute.isCurrentOf(context)!=true ||
          session.stage!=Stage.failed) return;
      _rotationEpoch++;
      _advances[key]?.reset();
      wake();
      unawaited(session.retry());
    };
  }

  Widget? _selectedRecorder() {
    final slot=selection.active;
    final key=selected;
    if (key==null) return null;
    final session=mixer[key];
    if (session==null || !s.recorder.owner || session.room==null || session.room?.link?.scheme=='file') return null;
    return _RecordAction(s,session,toolbar:true,current:_recordBinding(slot,key,session));
  }

  Iterable<String> get visible =>
      selection.slots.take(selection.count).whereType<String>();
  void group(String name, List<Room> list,{_WallDirectory? paging}) {
    _pool[name]=list;
    final directory=_WallChannels(paging==null?_ordering.sorted(name,list):
        paging.append(_directories[name]!.byKey.values,list,_ordering,name));
    _directories[name]=directory;
    groups[name]=directory.keys;
  }

  Room? _knownChannel(String key) {
    for (final directory in _directories.values) {
      final room=directory.byKey[key];
      if (room!=null) return room;
    }
    return null;
  }

  Channel _channel(Room room,{bool thumbnail=false,String? slotKey})=>Channel(
    slotKey??room.id.key,room.name,room.title.isEmpty?room.name:room.title,
    visiblePreview:thumbnail?_VisibleCover(s.covers,room.cover,160):null,
    description:room.id.source=='direct'?room.name:room.id.value,
    live:room.status==Broadcast.live,
  );

  ({int count,Channel Function(int) at,bool Function() current}) _browseChannels(String group,String query) {
    final directory=_directories[group]!;
    final keys=directory.matching(query);
    final before=selection;
    return (count:keys.length,
      at:(int index)=>_channel(directory.byKey[keys[index]]!,thumbnail:true),
      current:()=>mounted && !_closingWall &&
          (group!='热门' || _popularCurrent) &&
          identical(directory,_directories[group]) && before.active==selection.active &&
          before.layout==selection.layout && listEquals(before.slots,selection.slots));
  }

  void _editWallSearch() {
    _searchVersion++;
    if (_resolvingInput==null) return;
    _resolvingInput=null;
    if (mounted && !_closingWall) _observe();
  }

  @override
  void initState() {
    super.initState();
    _tr.activeListenable.addListener(_onTranslationActiveChanged);
    _watchCaptionSlot();
    s.desktop?.caption(this,'多画面');
    final desktop=s.desktop;
    if (desktop!=null) {
      _desktopEvents=s.window.modes.listen(_desktopMode);
      _pausedForWindow=desktop.playbackHidden && store.preference('desktopPauseWhenMinimized')==true;
      if (_pausedForWindow) mixer.setHidden(true);
    }
    _link = s.desktop?.createDisplayLink();
    group('关注', store.favorites);
    group('轮播列表', RoomQueue(store).read());
    group('历史记录', store.history);
    group('热门', []);
    group('网络电视', s.guide.channels);
    _wallProfiles=s.catalog.profileChanges?.listen(_wallProfileChanged);
    _restoreRotation();
    _wallChecks=Timer.periodic(const Duration(minutes:1),(_)=>unawaited(_checkPlayingCells()));
    final lifecycle=WidgetsBinding.instance.lifecycleState;
    _outside=_handheld && (lifecycle==AppLifecycleState.hidden || lifecycle==AppLifecycleState.paused);
    _wallLifecycle=AppLifecycleListener(onStateChange:_visibility);
    final previous=_loadMemory();
    final savedPlan=store.preference(_planKey);
    if(previous!=null) {
      if(savedPlan is! Map || !savedPlan.containsKey('fillAvailable')) {
        _plan.fillAvailable=previous['fillAvailable']==true;
      }
      if(savedPlan is! Map || !savedPlan.containsKey('smallCellsLowQuality')) {
        _plan.smallCellsLowQuality=previous['smallCellsLowQuality']==true;
      }
    }
    final saved = _tv?store.preference('tvMultiviewLayout'):previous?['layout']??store.preference('wallLayout');
    final layout = switch (saved) {
      'dual' => MatrixLayout.duo,
      'quad' => MatrixLayout.grid,
      _ => MatrixLayout.values.where((v) => v.name == saved).firstOrNull ??
          (_tv ? MatrixLayout.duo : MatrixLayout.grid),
    };
    // Old builds kept orientation separate from grid capacity. Restore
    // it into the actual layout so the selected tab, keys and rectangles
    // agree, and tapping the ordinary grid can always exit portrait mode.
    final effective=!_tv && vertical ? switch(layout) {
      MatrixLayout.grid=>MatrixLayout.vertical,
      MatrixLayout.duo=>MatrixLayout.stacked,
      _=>layout,
    } : layout;
    if (_tv) vertical = false;
    selection = ViewingSelection(slots:List<String?>.filled(_limit,null),sound:-1,
        layout:MatrixLayout.duo,auxiliary:_plan.count,rail:_plan.railCount)
        .changeLayout(_tv && store.preference('tvWallOverlay')==true?MatrixLayout.overlay:effective);
    if(previous!=null) {
      if (!_tv && !selection.supports(effective)) _savedWideLayout=previous['layout'] as String?;
      _offerLastWall(previous);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_closingWall && !_pendingWall) wake();
    });
  }

  @override
  void dispose() {
    _closingWall=true;
    _tr.activeListenable.removeListener(_onTranslationActiveChanged);
    unawaited(_leaseChanges?.cancel());
    if (_tr.activeListenable.value) {
      _tr.updateMultiViewLease(
        soundSlot: null,
        visibleRooms: const [],
        mixAudio: false,
      );
    }
    _wallBack.dispose();
    _wallChecks?.cancel();
    _wallLifecycle?.dispose();
    _forgetWallMedia();
    _pictures.clear();
    _captionTimer?.cancel();
    unawaited(_wallProfiles?.cancel());
    unawaited(_desktopEvents?.cancel());
    s.desktop?.caption(this,null);
    if(_memoryWrite!=null) _saveWall();
    hide?.cancel();
    rotation?.cancel();
    gainTimer?.cancel();
    _commitLevels();
    _tools.dispose();
    focus.dispose();
    _connection++;
    unawaited(_link?.disconnect());
    s.window.active(this, on: false, auto: false, awake: false);
    for (final advance in _advances.values) { advance.dispose(); }
    _advances.clear();
    for (final c in _chat.values) { c.dispose(); }
    _chat.clear();
    unawaited(mixer.dispose());
    super.dispose();
  }

  Timer? _saveLevels;
  final _pendingLevels=<RoomId,double>{};
  void _adjustLevel(String key,double value) {
    final room=rooms[key];
    if (room==null || !value.isFinite) return;
    final previous = mixer.level(key);
    mixer.setLevel(key,value);
    // Never wait for the volume write throttle when muting the last source.
    if ((previous > 0) != (mixer.level(key) > 0)) _syncMultiViewTranslationLease();
    // Persist manual changes only. Rotation can inherit this level without
    // changing the next host's own saved volume.
    _pendingLevels[room.id]=mixer.level(key);
    _saveLevels?.cancel();
    _saveLevels=Timer(const Duration(milliseconds:250),_commitLevels);
  }

  void _commitLevels() {
    _saveLevels?.cancel();
    _saveLevels=null;
    final changes=Map.of(_pendingLevels);
    _pendingLevels.clear();
    final audio=RoomAudio(store);
    var failed=false;
    for (final entry in changes.entries) {
      try {audio.save(entry.key,entry.value);}
      catch (_) {failed=true;}
    }
    if (failed && mounted && !_closingWall) notice(context,ClientWords.of(context,'音量未保存'));
  }

  void _loadLevel(String key,{bool manual=false}) {
    final room=rooms[key];
    if (room==null || !manual && mixer.hasLevel(key)) return;
    final level=_pendingLevels[room.id]??RoomAudio(store).level(room.id,
        desktop:s.desktop!=null,television:_tv);
    mixer.setLevel(key,level);
  }

  void sync() {
    // Retain hidden slots too. Expired candidates and replaced programmes
    // must not accumulate across long rotation sessions.
    final placed=selection.slots.whereType<String>().toSet();
    rooms.removeWhere((key,_)=>!placed.contains(key));
    mixer.retainLevels(placed);
    for (final key in visible) { _loadLevel(key); }
    _rememberWall();
    _observeWall(selectionChanged: true);
    updateScreen();
    final audio = selection.sound;
    unawaited(
      mixer.reconcile(visible.map((key) => rooms[key]!), {
        for (final id in visible)
          id: audio < 0 || (!mix && id != selection.slots[audio])
              ? 0
              : mixer.level(id),
      }, lowQuality:_plan.smallCellsLowQuality && selection.layout==MatrixLayout.focus
          ?selection.slots.take(selection.count).skip(1).whereType<String>().toSet()
          :const <String>{}),
    );
  }

  // A panel highlight is not an audio or decoder operation. Keep the
  // active-only chat scope, external display and saved selection in sync.
  void _panelChange(ViewingSelection next) {
    if (!mounted || _closingWall) return;
    if (selection.active == next.active || selection.sound != next.sound ||
        selection.layout != next.layout || selection.full != next.full ||
        selection.rail != next.rail || selection.auxiliary != next.auxiliary ||
        !listEquals(selection.slots, next.slots)) {
      change(next);
      return;
    }
    setState(() => selection = next);
    _rememberWall();
    _updateComments(visible.toSet());
    _sendSelection();
    wake();
  }

  void change(ViewingSelection next) {
    if (!mounted || _closingWall) return;
    for (var i=0;i<selection.count;i++) {
      if (i>=next.count || selection.slots[i]!=next.slots[i]) {
        _recordRevisions[i]=(_recordRevisions[i]??0)+1;
      }
    }
    if (selection.layout!=next.layout || selection.count!=next.count ||
        !listEquals(selection.slots,next.slots)) _rotationEpoch++;
    for (final key in next.slots.take(next.count).whereType<String>()) {
      if (!selection.slots.contains(key)) _loadLevel(key,manual:true);
    }
    // A manually relocated room cannot complete its old cell's pending
    // fallback request in the new position, even when both allow it.
    for (final entry in _advances.entries) {
      final old=selection.slots.indexOf(entry.key);
      if (old>=0 && (old>=next.count || next.slots[old]!=entry.key)) {
        entry.value.reset();
      }
    }
    if (!next.full) {
      _immersive = false;
      _hoverBar = false;
    }
    if (next.layout != selection.layout) {
      _savedWideLayout=null;
      final name = switch (next.layout) {
        MatrixLayout.grid => 'quad', MatrixLayout.duo => 'dual', _ => next.layout.name,
      };
      try {
        if (_tv) {
          savePreferenceGroup(store,{
            if (next.layout!=MatrixLayout.overlay) 'tvMultiviewLayout':name,
            'tvWallOverlay':next.layout==MatrixLayout.overlay,
          });
        } else {
          savePreferenceGroup(store,{'wallLayout':next.layout.name,if (vertical) 'wallVertical':false});
        }
      } catch (_) {
        notice(context,ClientWords.of(context,'保存失败'));
      }
      vertical = false;
    }
    if ((next.layout != selection.layout || next.count!=selection.count ||
        selection.sound>=0 && next.slots[selection.sound]==null) &&
        next.sound < 0 &&
        selection.sound >= 0) {
      final index = next.slots
          .take(next.count)
          .toList()
          .indexWhere((v) => v != null);
      if (index >= 0) next = next.copy(sound: index);
    }
    if (visible.isEmpty && next.slots[next.active] != null) {
      if (RoomAudio(store).silent) {
        _mutedRoom=next.slots[next.active];
        next=next.copy(sound:-1);
      } else if (next.sound==-1) {
        next=next.copy(sound:next.active);
      }
    }
    if(next.sound<0 && selection.sound>=0) _mutedRoom=selection.slots[selection.sound];
    setState(() => selection = next);
    sync();
    wake();
  }

  void wake() {
    if (!mounted || _closingWall || _outside || _pausedForWindow) return;
    if (hidden || _captionHidden) setState(() {hidden=false;_captionHidden=false;});
    _captionTimer?.cancel();
    final style=_plan.captionFor(selection.full);
    if (style.autoHide && !_inMenu && _pressed.isEmpty && !_hoverBar) {
      _captionTimer=Timer(const Duration(seconds:3),() {
        if (!mounted || _closingWall || _outside || _inMenu || _pressed.isNotEmpty ||
            !identical(style,_plan.captionFor(selection.full))) return;
        if (ModalRoute.isCurrentOf(context)!=true) return;
        setState(()=>_captionHidden=true);
      });
    }
    hide?.cancel();
    if (_inMenu || !selection.full || _typing() || !(_tv || _autoHide || _immersive) || _hoverBar || _pressed.isNotEmpty) return;
    hide = Timer(Duration(seconds:_immersive ? 3 : 5), () {
      if (!mounted || _closingWall || _outside || _hoverBar || _pressed.isNotEmpty ||
          _inMenu || !selection.full || _typing()) return;
      if (ModalRoute.of(context)?.isCurrent != true) { wake(); return; }
      setState(() => hidden = true);
      focus.requestFocus();
    });
  }

  bool _slotAudible(int index) {
    if(index<0 || index>=selection.count || selection.sound<0) return false;
    final key=selection.slots[index];
    return key!=null && (mix || selection.sound==index) && mixer.level(key)>0;
  }
  bool get _hasSound => _audibleSource != null;

  void _chooseAudio(int index,{bool mixed=false}) {
    if (index<0) { change(selection.copy(sound:-1));return; }
    if (index>=selection.count) return;
    final id=selection.slots[index];
    if (id==null) return;
    if (mixer.level(id)<=0) _adjustLevel(id,35);
    if (mix!=mixed) {
      mix=mixed;
      try { store.setPreference('mixAudio',mix); }
      catch (_) { notice(context,ClientWords.of(context,'保存失败')); }
    }
    change(selection.copy(sound:index));
  }

  void _toggleMix() {
    if (_closingWall || !mounted) return;
    // Muting, picking a room and mixing are three independent decisions.
    // Toggling mix while muted must not turn sound back on.
    setState(()=>mix=!mix);
    try { store.setPreference('mixAudio',mix); }
    catch (_) { notice(context,ClientWords.of(context,'保存失败')); }
    sync();
    wake();
  }

  void mute() {
    if (_hasSound) {
      change(selection.copy(sound: -1));
      return;
    }
    final visible=selection.slots.take(selection.count).toList();
    final previous=_mutedRoom==null?-1:visible.indexOf(_mutedRoom);
    final candidate=previous>=0?previous:visible.indexWhere((v)=>v!=null);
    if (candidate>=0) _chooseAudio(candidate,mixed:mix);
  }

  Future<void> _sortSource(String name) async {
    if (_WallOrdering.scope(name)==null) return;
    if (!await _ordering.choose(context,_tv,name) || !mounted || _closingWall) return;
    if (_pool[name] case final items?) setState(()=>group(name,items));
  }

  ({String label,VoidCallback? action})? get _popularPage {
    if (currentGroup!='热门') return null;
    if (_loadingPopular) return (label:'正在加载',action:null);
    final reader=_popular;
    if (!_popularFailed && reader?.more!=true) return null;
    final ticket=fetch;
    return (label:_popularFailed?'重试':'加载更多',action:(){
      if (!mounted || _closingWall || ticket!=fetch || currentGroup!='热门') return;
      unawaited(_readPopular(filter??'bilibili',append:reader!=null && reader.current));
    });
  }

  Future<void> _readPopular(String site,{bool append=false}) async {
    final token=++fetch;
    bool active()=>mounted && !_closingWall && token==fetch && currentGroup=='热门';
    setState(() {
      filter=site;
      _loadingPopular=true;
      _popularFailed=false;
      if (!append) {
        _popular=null;
        group('热门',const []);
      }
    });
    try {
      final reader=_popular??=_WallDirectory(s,s.catalog.lookup(site,Capability.directory),null);
      await reader.loadPage();
      if (!active()) return;
      if (!reader.current) {setState(_invalidatePopular);return;}
      setState(()=>group('热门',reader.rooms,paging:reader));
    } catch (error) {
      if (!active()) return;
      // A timed-out reader may still be fetching. Never reuse its cursor.
      setState(() {
        if (error is TimeoutException || !_popularCurrent) _invalidatePopular();
        _popularFailed=true;
      });
    } finally {
      if (active()) setState(()=>_loadingPopular=false);
    }
  }

  Future<void> browse(String name, {String? source}) async {
    _editWallSearch();
    currentGroup=name;
    if (name=='热门') return _readPopular(source??filter??'bilibili');
    final token=++fetch;
    try {
      final list=await _sourceRooms(name);
      if(!mounted || _closingWall || token!=fetch) return;
      setState(()=>group(name,list));
    } catch (_) {
      if (mounted && token == fetch) notice(context, '频道读取失败，点来源可重试');
    }
  }


  int _searchVersion=0;
  int? _resolvingInput;
  Future<void> fromInput(String input) async {
    final options=_switchTargets(s,input);
    if (options==null || _closingWall || ModalRoute.isCurrentOf(context)!=true) return;
    final version=++_searchVersion;
    _rotationEpoch++;
    final before=selection;
    _resolvingInput=version;
    bool current()=>mounted && !_closingWall && _searchVersion==version &&
        identical(selection,before) && ModalRoute.isCurrentOf(context)==true;
    try {
      final room=await _resolveRoomInput(context,s,options,current);
      if(current() && room!=null) _tuneSlot(before.active,room);
    } catch (e) {
      if(current()) notice(context,ClientWords.of(context,e is Failure?e.description:'链接解析失败，请稍后重试'));
    } finally {
      if (_resolvingInput==version) {
        _resolvingInput=null;
        if (mounted && !_closingWall) _observe();
      }
    }
  }

  void _leaveFullScreen() {
    if (selection.full) change(selection.copy(full:false));
  }

  void back() {
    if (!mounted || _closingWall || ModalRoute.isCurrentOf(context)!=true) return;
    if (selection.full) {
      _leaveFullScreen();
    } else {
      unawaited(Navigator.of(context).maybePop());
    }
  }

  KeyEventResult onKey(FocusNode node, KeyEvent event) {
    final keys = HardwareKeyboard.instance;
    if (event is! KeyDownEvent || keys.isControlPressed || keys.isMetaPressed ||
        keys.isAltPressed || keys.isShiftPressed || ModalRoute.of(context)?.isCurrent != true ||
        _typing())
      return KeyEventResult.ignored;
    final key = event.logicalKey;
    // Leave Back to the enclosing route even when the tools are hidden.
    // Waking the toolbar first would consume the remote's only press.
    if (_tv && (key==LogicalKeyboardKey.gameButtonB || key==LogicalKeyboardKey.browserBack ||
        key==LogicalKeyboardKey.goBack)) return KeyEventResult.ignored;
    if (event.synthesized) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.escape) {
      back();
    } else if (key == LogicalKeyboardKey.keyI) {
      _toggleImmersive();
    } else if (key == LogicalKeyboardKey.keyM) {
      mute();
    } else if (key == LogicalKeyboardKey.keyF ||
        key == LogicalKeyboardKey.f11) {
      change(selection.copy(full: !selection.full));
    } else if (key == LogicalKeyboardKey.contextMenu) {
      final slot=_focusedSlot;
      wake();
      settings(slot!=null && slot<selection.count?slot:null);
    } else if (hidden) {
      wake();
    } else {
      wake();
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // A short URL or restored card may only acquire its canonical channel
  // after playback starts. Preserve the slot key that owns the decoder.
  String? _occupiedKey(Room candidate) {
    if (selection.slots.contains(candidate.id.key)) return candidate.id.key;
    for (final key in selection.slots.whereType<String>()) {
      final actual=mixer[key]?.room??rooms[key];
      if (actual?.id==candidate.id || actual?.chatRoom==candidate.chatRoom) return key;
    }
    return null;
  }

  int _findSlot(Room candidate) {
    final key=_occupiedKey(candidate);
    final index=key==null?-1:selection.slots.indexOf(key);
    return index<selection.count?index:-1;
  }

  bool _rebind(Room candidate) {
    final key=candidate.id.key;
    if (!selection.slots.contains(key) ||
        !Mixer.changedProgramme(mixer[key]?.room??rooms[key],candidate)) return false;
    _rotationEpoch++;
    final index=selection.slots.indexOf(key);
    _invalidateCaptionChoice(index);
    _recordRevisions[index]=(_recordRevisions[index]??0)+1;
    _advances.remove(key)?.dispose();
    _chat.remove(key)?.dispose();
    mixer.replaceProgramme(key);
    rooms[key]=candidate;
    return true;
  }

  void _pickFromPanel(String name,String key) {
    if (name=='热门' && !_popularCurrent) return;
    final candidate=_directories[name]?.byKey[key];
    if (candidate==null || _closingWall) return;
    _rebind(candidate);
    if (!selection.slots.contains(key)) rooms[key]=candidate;
    // Preserve the inline panel's swap behavior for an occupied slot.
    change(selection.replace(_occupiedKey(candidate)??key));
  }

  void _tuneSlot(int slot,Room candidate) {
    if (!mounted || slot<0 || slot>=selection.count) return;
    _rebind(candidate);
    final here=_findSlot(candidate);
    if(here>=0) {
      change(selection.copy(active:here));
      return;
    }
    rooms[candidate.id.key]=candidate;
    change(selection.copy(active:slot).replace(_occupiedKey(candidate)??candidate.id.key));
  }

  Future<_SlotChoice?> _chooseSlot(int slot,{String? initialSource}) {
    final key=selection.slots[slot];
    hide?.cancel();
    return _roomSheet<_SlotChoice>(context,_WallChooser(
      s:s,slot:slot,slotOf:_findSlot,current:key==null?null:mixer[key]?.room??rooms[key],
      ordering:_ordering,initialSource:initialSource,
      level:key==null ? 0.0 : mixer.level(key),volume:(value) {
        if(!mounted || key==null || selection.slots[slot]!=key) return;
        _adjustLevel(key,value);
        gainTimer??=Timer(const Duration(milliseconds:50),() {
          gainTimer=null;
          if(mounted) {setState((){});sync();}
        });
      }),width:448,label:'关闭选台');
  }

  Future<void> _commentScope(BuildContext ctx) async {
    if(!_onPicture(store)) { notice(ctx,'请先在弹幕设置中开启画面弹幕'); return; }
    const options=_CommentScope.values;
    final n=await _systemChoice(ctx,_tv,ClientWords.of(ctx,'弹幕范围'),
      [for (final entry in options) ClientWords.of(ctx,entry.label)],
      selected:options.indexOf(_scope));
    if (n==null || !ctx.mounted || !mounted || _closingWall) return;
    if (options[n]==_CommentScope.custom) {
      await _editWallChat(from:ctx,chooseCells:true);
      return;
    }
    if (options[n]==_scope) return;
    setState(()=>_scope=options[n]);
    _updateComments(visible.toSet());
    _rememberWall();
  }

  Future<void> settings([int? index,String? initialSource]) async {
    if (!mounted || _closingWall || _inMenu || ModalRoute.isCurrentOf(context)!=true) return;
    _rotationEpoch++;
    if (index != null && index >= 0 && index < selection.count && index != selection.active) {
      _panelChange(selection.copy(active:index));
    }
    if(_tv) { await _tvActions(); return; }
    if (index!=null) {
      final slot=selection.active;
      final before=selection;
      final request=_searchVersion;
      final choice=await _chooseSlot(slot,initialSource:initialSource);
      if (!mounted || _closingWall || request!=_searchVersion) return;
      wake();
      if (_pool[currentGroup] case final items?) setState(()=>group(currentGroup,items));
      if(!identical(selection,before)) return;
      if (choice==null) return;
      if (choice.room case final candidate?) { _tuneSlot(slot,candidate); return; }
      if (!choice.options) return;
    }
    await _slotSettings();
  }

  Future<void> _slotPlayback(int slot,String key,WatchSession session,bool quality) async {
    final current=_recordBinding(slot,key,session);
    if (!current()) return;
    _rotationEpoch++;
    hide?.cancel();
    try {
      await _choosePlayback(context,s,session,quality:quality,current:current,
        prefix:ClientWords.of(context,'画面 {slot}',args:{'slot':slot+1})+' · ',retry:() {
          _advances[key]?.reset();
          return session.retry();
        });
    } finally {
      if(mounted) { wake(); _observe(); }
    }
  }

  Future<void> _slotSettings() async {
    final originalSlot=selection.active;
    final id = selected;
    final session = id == null ? null : mixer[id];
    final recordRoom=session?.room;
    final recordCurrent=id!=null && session!=null?_recordBinding(originalSlot,id,session):null;
    hide?.cancel();
    final panel=await showModalBottomSheet<_WallPanel>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, draw) {
          void edit(VoidCallback action) {
            setState(action);
            draw(() {});
            sync();
          }

          Widget picker(String title,DropdownButton<String> menu) {
            final scale=MediaQuery.textScalerOf(ctx).scale(16)/16;
            return LayoutBuilder(builder:(_,box) {
              final compact=box.maxWidth<480*scale;
              return ListTile(title:AstraText(title),subtitle:compact?menu:null,
                  trailing:compact?null:SizedBox(width:box.maxWidth*.42,child:menu));
            });
          }
          Widget option(
            String key,
            String label,
            bool checked,
            ValueChanged<bool> f,
          ) => SwitchListTile(
            title: AstraText(label),
            value: checked,
            onChanged: (v) => edit(() {
              f(v);
              store.setPreference(key, v);
            }),
          );
          final slotRoom=session?.room??(id==null?null:rooms[id]);
          return ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * .78,
            ),
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  leading:const Icon(AstraIcons.danActive),
                  title:const AstraText('多画面弹幕样式'),
                  subtitle:AstraText(_ink==null?'跟随直播间设置':'多画面独立样式'),
                  onTap:() { Navigator.pop(ctx); unawaited(_editWallChat()); }),
                ListTile(
                  leading:const Icon(Icons.filter_list),
                  title:const AstraText('弹幕范围'),
                  subtitle:AstraText(_onPicture(store)?_scope.label:'请先在弹幕设置中开启画面弹幕'),
                  trailing:const Icon(Icons.chevron_right),
                  enabled:_onPicture(store),
                  onTap:() async {
                    await _commentScope(ctx);
                    if(ctx.mounted) draw((){});
                  }),
                ListTile(
                  leading: const Icon(AstraIcons.switchRoom),
                  title: AstraText('第 {index} 格换台',args:{'index':originalSlot+1}),
                  subtitle: slotRoom==null?const AstraText('尚未选台'):Text(slotRoom.name),
                  onTap: () {
                    Navigator.pop(ctx);
                    unawaited(settings(selection.active));
                  },
                ),
                ListTile(
                  leading:const Icon(Icons.add_link),title:const AstraText('通过链接或手机输入换台'),
                  onTap:() async {
                    final before=selection;
                    final request=_searchVersion;
                    Navigator.pop(ctx);
                    final room=await _enterLink(context,s,slot:before.active);
                    if (!mounted || _closingWall || request!=_searchVersion || room==null ||
                        !identical(before,selection) ||
                        ModalRoute.isCurrentOf(context)!=true) return;
                    _tuneSlot(before.active,room);
                  }),
                if (session != null) ...[
                  if (session.stage == Stage.playing || session.stage == Stage.paused)
                    ListTile(
                      title:AstraText(session.stage == Stage.paused ? '继续播放本格' : '暂停本格'),
                      leading:Icon(session.stage == Stage.paused ? AstraIcons.play : AstraIcons.playActive),
                      onTap:() { Navigator.pop(ctx); unawaited(session.toggle()); },
                    ),
                  if (id != null) ...[
                    if (slotRoom!=null && !slotRoom.roomRecording &&
                        s.chat.containsKey(slotRoom.chatRoom.source))
                      SwitchListTile(
                        title:const AstraText('本格弹幕'),
                        subtitle:AstraText(_onPicture(store)?'开关保留在此格，显示时机由弹幕范围决定。':'请先在弹幕设置中开启画面弹幕'),
                        value:_onPicture(store) && _cellChatEnabled(id),
                        onChanged:!_onPicture(store)?null:(v) {
                          if (!mounted || !ctx.mounted || selection.active!=originalSlot ||
                              selected!=id || !identical(mixer[id],session)) return;
                          setState(()=>_setSlotChat(id,v));
                          _updateComments(visible.toSet());
                          _rememberWall();
                          draw((){});
                        },
                      ),
                    ListTile(
                      leading:const Icon(AstraIcons.fit),
                      title:const AstraText('本格画面比例'),
                      subtitle:AstraText(_fitModes[_slotFits[selection.active]]??'跟随全局'),
                      onTap:() async {
                        await _chooseFit(ctx,selection.active);
                        if(ctx.mounted) draw((){});
                      }),
                    ListTile(
                      title:const AstraText('仅收听本格'),leading:const Icon(AstraIcons.soundActive),
                      onTap:() {
                        Navigator.pop(ctx);
                        if (recordCurrent?.call()==true) _chooseAudio(originalSlot);
                      }),
                  ],
                  if(id!=null && rooms[id]!=null)
                    ListTile(leading:const Icon(Icons.equalizer),title:const AstraText('本房间音量增益'),
                      trailing:Text(_decibels(RoomAudio(store).trim(rooms[id]!.id))),
                      onTap:() async {
                        final target=rooms[id]?.id;
                        if(target==null || !identical(mixer[id],session)) return;
                        await _roomTrim(ctx,store,target,session);
                        if(mounted && ctx.mounted) draw((){});
                      }),
                  if (recordRoom!=null && recordCurrent!=null)
                    _RecordAction(s,session,row:true,bound:recordRoom,current:recordCurrent),
                  ListTile(
                    leading: const Icon(AstraIcons.refresh),
                    title: const AstraText('重新连接'),
                    onTap: () {
                      Navigator.pop(ctx);
                      if (recordCurrent?.call()!=true) return;
                      _advances[id]?.reset();
                      unawaited(session.retry());
                    },
                  ),
                  if(id!=null && session.info!=null)
                    for(final quality in [true,false])
                      ListTile(
                        title:AstraText(quality?'画质':'播放线路'),
                        leading:Icon(quality?AstraIcons.quality:AstraIcons.line),
                        trailing:const Icon(Icons.chevron_right),
                        onTap:() {
                          Navigator.pop(ctx);
                          if (recordCurrent?.call()==true) unawaited(_slotPlayback(originalSlot,id,session,quality));
                        },
                      ),
                  ListTile(
                    title: Text(
                      ClientWords.of(ctx,'本格音量')+'  '+mixer.level(id!).round().toString()+'%',
                    ),
                    subtitle: Slider(
                      value: mixer.level(id),
                      max: 100,
                      onChanged: (v) => edit(() => _adjustLevel(id,v)),
                      onChangeEnd:(_)=>_commitLevels(),
                    ),
                  ),
                ],
                if (_link != null)
                  ListTile(leading:Icon(_projecting?AstraIcons.displaysActive:AstraIcons.displays),title:const AstraText('选择联动显示器'),
                    subtitle:const AstraText('工具栏单击开关，右键或长按重新选择'),
                    onTap:() { Navigator.pop(ctx); unawaited(_project(choose:true)); }),
                ListTile(leading:const Icon(Icons.subtitles_outlined),title:const AstraText('实时字幕与翻译'),
                  onTap:(){Navigator.pop(ctx);unawaited(_openWallTranslation());}),
                option('mixAudio', '同时播放各格声音', mix, (v) => mix = v),
                option('wallLabels', '显示格号和主播名', labels, (v) => labels = v),
                ListTile(leading:const Icon(Icons.layers_outlined),title:const AstraText('主辅叠加与画面标题'),
                  onTap:(){Navigator.pop(ctx);unawaited(_editPlan());}),
                option('wallFill','所有画面铺满',fill,(v) { fill = v; _slotFits.clear(); }),
                ListTile(
                  title:const AstraText('显示模式'),
                  subtitle:AstraText(_immersive?'沉浸':selection.full?'全屏':'常规'),
                  onTap:() { Navigator.pop(ctx); unawaited(_displayMode()); },
                ),
                option('multiviewAutoHideControls','全屏控件自动隐藏',_autoHide,(v) => _autoHide = v),
                picker('全屏控件位置',DropdownButton<String>(
                    isExpanded:true,value:_corner,
                    items:[for (final e in _corners.entries)
                      DropdownMenuItem(value:e.key,child:AstraText(e.value.$2,maxLines:1,overflow:TextOverflow.ellipsis))],
                    onChanged:(v) {
                      if (v == null) return;
                      edit(() { _corner = v; store.setPreference('multiviewControlsCorner',v); });
                    },
                  ),
                ),
                ListTile(
                  title: const AstraText('画面亮度'),
                  subtitle: Slider(
                    value: brightness,
                    min: .25,
                    max: 1,
                    onChanged: (v) => edit(() => brightness = v),
                  ),
                ),
                picker('热门来源',DropdownButton<String>(
                    isExpanded:true,value: filter ?? 'bilibili',
                    items: [
                      for (final site in s.catalog.all)
                        if (site.capabilities.contains(Capability.directory) &&
                            site.id != 'iptv')
                          DropdownMenuItem(
                            value: site.id,
                            child: Text(site.title,maxLines:1,overflow:TextOverflow.ellipsis),
                          ),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      edit(() => filter = v);
                      if (currentGroup == '热门') browse('热门', source: v);
                    },
                  ),
                ),
                ListTile(
                  title:const AstraText('播放失败自动换台'),
                  subtitle:Text(_failureSummary),
                  onTap:()=>Navigator.pop(ctx,_WallPanel.failure),
                ),
                ListTile(
                  leading:Icon(rotating?AstraIcons.switchRoomActive:AstraIcons.switchRoom),
                  title:const AstraText('定时轮播'),
                  subtitle:Text(rotating?'每 $period 秒切换 · 逐格设置来源和顺序':'尚未开启 · 逐格设置来源和顺序'),
                  trailing:const Icon(Icons.chevron_right),
                  onTap:()=>Navigator.pop(ctx,_WallPanel.rotation),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (!mounted || _closingWall) return;
    if (panel!=null && ModalRoute.of(context)?.isCurrent==true) {
      if (panel==_WallPanel.rotation) {
        await _editRotation();
      } else {
        await _failureOptions();
      }
    }
    if (mounted && !_closingWall) { wake(); _observe(); }
  }

  void _slide(int slot,bool left,double delta) {
    if (slot < 0 || slot >= selection.count) return;
    final key = selection.slots[slot];
    if (left) {
      setState(() => brightness = (brightness + delta).clamp(.25,1.0).toDouble());
    } else if (key != null) {
      _adjustLevel(key,mixer.level(key) + delta * 100);
      if (selection.sound >= 0 && (mix || selection.sound == slot)) {
        gainTimer ??= Timer(const Duration(milliseconds:50),() {
          gainTimer = null;
          if (mounted) {setState((){});sync();}
        });
      } else {
        change(selection.copy(sound:slot));
      }
    }
    wake();
  }

  Widget _voiceCell(Room room,bool audible) => RepaintBoundary(
      child:LayoutBuilder(builder:(context,box) {
    final side=math.min(box.maxWidth,box.maxHeight);
    final photo=room.avatar??room.cover;
    final title=room.name.isEmpty?ClientWords.of(context,'音频直播'):room.name;
    final diameter=(side*.37).clamp(22.0,78.0).toDouble();
    return Semantics(label:title+', '+ClientWords.of(context,'音频直播'),child:ExcludeSemantics(
      child:DecoratedBox(decoration:const BoxDecoration(gradient:LinearGradient(
        begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[Color(0xff23344c),Color(0xff101722)])),
        child:Center(child:FittedBox(fit:BoxFit.scaleDown,child:Column(mainAxisSize:MainAxisSize.min,children:[
          Container(width:diameter,height:diameter,padding:const EdgeInsets.all(2),
            decoration:BoxDecoration(shape:BoxShape.circle,border:Border.all(
                width:1.5,color:audible?const Color(0xffb7caff):Colors.white24)),
            child:ClipOval(child:_VisibleCover(s.covers,photo,144,
                fallback:const ColoredBox(color:Colors.white10,child:Icon(AstraIcons.listenActive,color:Colors.white))))),
          if (side>=96) Padding(padding:const EdgeInsets.only(top:6),
              child:SizedBox(width:math.max(1.0,box.maxWidth-24),child:Text(title,
                textAlign:TextAlign.center,maxLines:1,overflow:TextOverflow.ellipsis,
                style:const TextStyle(color:Colors.white,fontSize:13,fontWeight:FontWeight.w600)))),
        ]))))));
  }));

  Widget video(String id, bool audible) {
    final session = mixer[id];
    final device = session?.active;
    final index=selection.slots.indexOf(id);
    late final ink=_ink??_standardInk();
    final compact=selection.layout==MatrixLayout.overlay && index>0 && _plan.look(index).smallChat;
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (session?.sourceAudioOnly==true && session?.room!=null)
            _voiceCell(session!.room!,audible)
          else if (device != null)
            (s.wallDisplay??s.display)(device,_fitFor(index)),
          if (_chat[id] case final comments?)
            ClipRect(child:_FlightCanvas(
              key:ValueKey(comments),input:comments.input.stream,covers:s.covers,family:s.activeFont(true),
              streamer:session?.room?.name??rooms[id]?.name,showNames:store.preference('showChatNames')!=false,
              showGifts:store.preference('danmakuShowGifts')==true,
              preferences:store,running:session?.stage == Stage.playing ||
                  session?.stage==Stage.paused && store.preference('danmakuPausedBehavior')=='continue',floating:false,
              size:compact?math.min(12.0,ink.size):ink.size,
              speed:ink.speed,opacityOverride:_ink?.opacity,areaLimit:1,
            )),
          if (session?.stage == Stage.failed)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: AstraText(
                  session?.problem?.description ?? (_tv?'播放失败':'长按重试'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
            )
          else if (session?.stage==Stage.paused && session?.active==null)
            Center(child:Icon(Icons.pause_circle_outline,color:Colors.white,semanticLabel:ClientWords.of(context,'已暂停')))
          else if (session?.stage != Stage.playing &&
              session?.stage != Stage.paused)
            const Center(
              child: SizedBox.square(
                dimension: 20,
                child: AstraActivity(size:20,color:Colors.white),
              ),
            ),
          if (brightness < 1)
            ColoredBox(color: Colors.black.withValues(alpha: 1 - brightness)),
        ],
      ),
    );
  }

  Widget _tileCaption(String id, int index, CaptionLayoutGeometry geometry) =>
    ValueListenableBuilder<bool>(
      valueListenable: _tr.activeListenable,
      builder: (ctx, active, _) {
        // P1-7: Zero StreamBuilder subscriptions while translation is OFF.
        if (!active || _captionSlot != index) return const SizedBox.shrink();
        return StreamBuilder<void>(
          stream: _tr.changes,
          builder: (ctx, _) {
            final p = _tr.preferences;
            final lease = _tr.activeMultiViewLease;
            final roomKey = _captionRoom(id)?.id.key;
            final leaseMatches =
                lease != null &&
                roomKey != null &&
                lease.cellId == 'slot-$index' &&
                lease.roomId == roomKey;
            if (!p.enabled ||
                _tr.activeMultiViewLeaseSlot != index ||
                !leaseMatches) {
              return const SizedBox.shrink();
            }
            final rawCap = _tr.activeCaption;
            final capBinding = _tr.activeCaptionBinding;
            // P1-6 / P1-10: Require exact, non-null caption provenance match
            // against current roomId + leaseGeneration + inputGeneration!
            final bindingMatches =
                capBinding != null &&
                capBinding.roomKey == roomKey &&
                capBinding.leaseGeneration != null &&
                capBinding.leaseGeneration == lease.leaseGeneration &&
                capBinding.inputGeneration != null &&
                capBinding.inputGeneration == lease.inputGeneration;
            final allowCap =
                rawCap != null &&
                bindingMatches &&
                (!rawCap.isFromExistingSubtitle ||
                    _tr.snapshot.renderOwner ==
                        SubtitleRenderOwner.translationOverlay);
            return LiveCaptionOverlay(
              enabled: true,
              geometry: geometry,
              isTelevision: _tv,
              controlsVisible: false,
              locked: hidden,
              appearance: _toUiAppearance(p, effectiveMode: _tr.snapshot.activeDisplayMode),
              caption: allowCap ? _toUiCaptionLine(rawCap) : null,
              fontFamily: s.activeFont(true),
              onOpenTranscript: () {
                final current = _tr.activeMultiViewLease;
                if (!mounted || _closingWall || hidden || current == null ||
                    _tr.activeMultiViewLeaseSlot != index ||
                    current.roomId != roomKey ||
                    current.leaseGeneration != lease.leaseGeneration ||
                    current.inputGeneration != lease.inputGeneration) return;
                unawaited(_openWallTranscript(roomKey));
              },
            );
          },
        );
      },
    );

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: focus,
    autofocus: !_tv,
    onKeyEvent: onKey,
    child: Listener(
      onPointerDown: (e) { _pressed.add(e.pointer); wake(); },
      onPointerUp: (e) { _pressed.remove(e.pointer); wake(); },
      onPointerCancel: (e) { _pressed.remove(e.pointer); wake(); },
      onPointerHover: (_) => wake(),
      child: MouseRegion(
        cursor: hidden ? SystemMouseCursors.none : MouseCursor.defer,
        child:Scaffold(body:Column(children:[
          if(_outputNotice case final warning?) SafeArea(bottom:false,child:Material(
            color:Theme.of(context).colorScheme.surfaceContainerHigh,
            child:ConstrainedBox(
              constraints:BoxConstraints(maxHeight:MediaQuery.sizeOf(context).height*.42),
              child:SingleChildScrollView(
                padding:const EdgeInsets.symmetric(horizontal:12,vertical:4),
                child:OverflowBar(spacing:8,alignment:MainAxisAlignment.end,children:[
                  Semantics(liveRegion:true,child:Text(
                    ClientWords.of(context,warning=='副屏连接已断开'?'扩展屏幕已断开':warning)+
                    ' · '+ClientWords.of(context,'本机仍保留原画面和声音'))),
                  TextButton(onPressed:()=>setState(()=>_outputNotice=null),child:const AstraText('留在主屏')),
                  TextButton(onPressed:()=>_project(choose:true),child:const AstraText('重新选择')),
                ]),
              ),
            ))),
          Expanded(key:const ValueKey('matrix'),child:MultiRoomPanel(
          audible:_slotAudible,chooseAudio:(slot)=>_chooseAudio(slot),
          onMute:mute,onMix:_toggleMix,
          television:_tv,plan:_plan,onPlan:_editPlan,
          televisionFrame:_tv?_tvFrame:null,focusRevision:_focusRevision,
          onComments:_editWallChat,onMode:_displayMode,
          chatActive:_onPicture(store) && _scope!=_CommentScope.none,
          translationSlot:_captionSlot,
          captionOverlay:_tileCaption,
          translationEnabled:_tr.activeListenable.value,
          translationBadgeLabel:ClientWords.of(context,'实时翻译'),onTranslation:_openWallTranslation,
          onTools:_tools.requestFocus,
          record:_selectedRecorder(),
          onFocused:(i) {
            // Hiding chrome moves focus to the wall. Keep the last tile
            // for Menu, without changing the active tile or its audio.
            if (i!=null || !_tv || !hidden) _focusedSlot=i;
          },
          onNavigate:wake,captionHidden:_captionHidden,
          corner:_corners[_corner]!.$1,
          autoHide:_autoHide || _immersive,
          onHoverBar:(on) { _hoverBar = on; if (mounted) wake(); },
          onSlide:_slide,
          projecting:_projecting,
          onProjection:_link == null ? null : () => _project(),
          pickDisplay:_link == null ? null : () => _project(choose:true),
          value: selection,
          onChange: _panelChange,
          video: video,
          sources: groups,
          catalogue: [for (final entry in rooms.entries)
            _channel(mixer[entry.key]?.room??entry.value,slotKey:entry.key)],
          browseChannels:_browseChannels,popularPage:_popularPage,
          onBack: back,
          onSettings: settings,
          onSlotMenu: settings,retryTile:_retryTile,
          onSource: browse,
          onSortSource:_sortSource,onPick:_pickFromPanel,
          onExplore:(name)=>settings(selection.active,name),
          onEditSearch:_editWallSearch,onLink:fromInput,
          immersive: hidden,
          mixed: mix,
          vertical: false,
          obscureLabels: !labels,
        )),
        ])),
      ),
    ),
  );
}

/// Subscriptions follow the identity of the channel, never its position.
final class _RoomComments {
  final RoomId id;
  final ChatBroadcast? target;
  _RoomComments(this.id,Library store,this.target,Stream<String>? profileChanges) {
    void feed(ChatEvent e,[Duration age=Duration.zero]) {
      if (!input.isClosed) input.add(_ChatPaint(e,null,queuedFor:age));
    }
    session = ChatSession(() {},(_) {},capacity:60,showQueued:feed,retract:feed,
        listGift:(_)=>false,
        flyGifts:()=>store.preference('danmakuShowGifts')==true,
        preferences:store,filter:ChatFilter(store),profileChanges:profileChanges);
  }
  final input = StreamController<_ChatPaint>.broadcast();
  late final ChatSession session;
  void dispose() {
    session.close();
    unawaited(input.close());
  }
}
