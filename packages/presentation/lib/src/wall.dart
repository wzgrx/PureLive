part of '../astra_presentation.dart';

enum _CommentScope {
  none('未开启'),active('仅选中画面'),audible('跟随出声画面'),all('全部画面'),custom('逐格设置');
  const _CommentScope(this.label);
  final String label;
}

class _Wall extends StatefulWidget {
  const _Wall(this.services);
  final Services services;
  @override
  State<_Wall> createState() => _WallState();
}

class _WallState extends State<_Wall> with _ResumePlaybackChecks<_Wall> {
  @override
  void resumePlaybackChecks() {
    if(!_inMenu) _observe();
  }

  Services get s => widget.services;
  Library get store => s.library;
  final _advances = <String,AutoAdvance>{};
  final _chat = <String,_RoomComments>{};
  final _enabled = <String>{};
  late _WallInk? _ink=_WallInk.read(store.preference(_inkKey));
  _CommentScope _scope=_CommentScope.none;
  bool _commentsFor(String key)=>switch (_scope) {
    _CommentScope.none=>false,
    _CommentScope.active=>key==selected,
    _CommentScope.audible=>selection.sound>=0 && mixer.level(key)>0 &&
        (mix || selection.slots[selection.sound]==key),
    _CommentScope.all=>true,
    _CommentScope.custom=>_enabled.contains(key),
  };

  void _setSlotChat(String id,bool active) {
    if (_scope!=_CommentScope.custom) {
      final current=visible.where(_commentsFor).toList();
      _enabled..clear()..addAll(current);
      _scope=_CommentScope.custom;
    }
    if (active) { _enabled.add(id); } else { _enabled.remove(id); }
    if (_enabled.isEmpty) _scope=_CommentScope.none;
  }
  final _fits=<int,BoxFit>{};
  Timer? _memoryWrite;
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
    if (!_onPicture(store)) {
      for (final c in _chat.values) { c.dispose(); }
      _chat.clear();
      return;
    }
    for (final key in _chat.keys.toList()) {
      if (!keys.contains(key) || !_commentsFor(key) || mixer[key]?.stage == Stage.failed) {
        _chat.remove(key)?.dispose();
      }
    }
    for (final key in keys) {
      if (!_commentsFor(key) || mixer[key]?.stage != Stage.playing) continue;
      final id = (mixer[key]?.room ?? rooms[key]!).chatRoom;
      if (_chat[key]?.id!=id) _chat.remove(key)?.dispose();
      final source = s.chat[id.source];
      if (source != null) _chat.putIfAbsent(key,() => _RoomComments(id,source,store));
    }
  }

  DisplayLink? _link;
  bool _projecting=false, _changingOutput=false;
  int _connection=0;

  void _sendSelection() {
    if (!_projecting) return;
    final id = selected;
    final session = id == null ? null : mixer[id];
    final lines = session?.info?.lines;
    final index = session?.selected ?? -1;
    final playable = session?.stage == Stage.playing || session?.stage == Stage.paused;
    final line = playable && lines != null && index >= 0 && index < lines.length ? lines[index] : null;
    _link?.select(line,paused:session?.stage == Stage.paused,fit:_fitFor(selection.active).name);
  }

  Future<void> _project({bool choose=false}) async {
    final link = _link;
    if (_changingOutput || link == null) return;
    _changingOutput = true;
    try {
      if (_projecting && !choose) {
        _connection++;
        setState(() => _projecting = false);
        await link.disconnect();
        return;
      }
      final options = link.screens();
      final remembered = store.preference('multiviewProjectionDisplay');
      final previous = options.where((d)=>d.id==remembered && !d.current).firstOrNull;
      if (options.where((d)=>!d.current).isEmpty) {
        notice(context,'请连接另一台扩展显示器后重试');
        return;
      }
      String? key = previous?.id;
      if (choose || key == null) {
        key = await showDialog<String>(context:context,builder:(ctx) => SimpleDialog(
          title:const Text('将选中画面联动到'),
          children:[
            for (final screen in options)
              ListTile(
                enabled:!screen.current,
                selected:screen.id == remembered,
                title:Text(screen.label),
                subtitle:Text(screen.current?'当前窗口所在屏幕':
                    screen.id==remembered?'上次使用的屏幕':'播放选中画面，声音保留在本窗口'),
                leading:Icon(screen.current?Icons.desktop_windows:Icons.connected_tv),
                onTap:screen.current?null:() => Navigator.pop(ctx,screen.id),
              ),
            if (previous==null && remembered!=null && remembered!='unset')
              const Padding(padding:EdgeInsets.all(16),child:Text('上次的显示器已断开或正在使用，请重新选择。')),
            SimpleDialogOption(onPressed:() => Navigator.pop(ctx),child:const AstraText('取消')),
          ],
        ));
        if (!mounted || key == null) return;
      }
      final ticket = ++_connection;
      if (_projecting) {
        setState(() => _projecting = false);
        await link.disconnect();
        if (!mounted || ticket != _connection) return;
      }
      await link.connect(key,(reason) {
        if (!mounted || ticket != _connection) return;
        _connection++;
        setState(() => _projecting = false);
        if (reason != null) notice(context,reason);
      });
      if (!mounted || ticket != _connection) return;
      store.setPreference('multiviewProjectionDisplay',key);
      setState(() => _projecting = true);
      _sendSelection();
    } catch (e) {
      if (!mounted) return;
      notice(context,e is Failure?e.description:'联动未启动，请检查显示器或重新选择');
    } finally {
      _changingOutput = false;
      if (mounted) wake();
    }
  }

  Future<void> _displayMode() async {
    if(!mounted || ModalRoute.of(context)?.isCurrent!=true) return;
    var mode=_immersive?1:selection.full?2:0;
    const labels=['常规','沉浸','全屏'];
    hide?.cancel();
    final result=await _roomSheet<int>(context,StatefulBuilder(builder:(ctx,draw)=>
      SingleChildScrollView(padding:const EdgeInsets.all(16),child:Column(
        crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Row(children:[
            Expanded(child:Text('显示模式',style:Theme.of(ctx).textTheme.titleLarge)),
            IconButton(tooltip:'关闭',onPressed:()=>Navigator.pop(ctx),icon:const Icon(Icons.close)),
          ]),
          Wrap(spacing:8,runSpacing:6,children:[
            for(final pair in labels.indexed)
              ChoiceChip(label:Text(pair.$2),selected:mode==pair.$1,onSelected:(_)=>draw(()=>mode=pair.$1)),
          ]),
          const SizedBox(height:12),
          Text(['同时显示选台区和画面','操作结束 3 秒后收起控件，轻触画面唤醒',
            _autoHide?'全屏播放，5 秒后收起工具栏':'全屏播放，保留工具栏'][mode]),
          OverflowBar(spacing:8,children:[
            TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('取消')),
            FilledButton(onPressed:()=>Navigator.pop(ctx,mode),child:const Text('应用')),
          ]),
        ]))),width:396,label:'取消显示模式');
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


  AutoAdvance _makeAdvance(String identity) {
    var key = identity;
    late final AutoAdvance advance;
    advance = AutoAdvance(s.catalog,store,
      canMove:() => mounted && !_inMenu && ModalRoute.of(context)?.isCurrent == true &&
          visible.contains(key) && !(rotating && _rotationRules.containsKey(selection.slots.indexOf(key))),
      occupied:(room) => selection.slots.contains(room.id.key) || _findSlot(room)>=0,
      replace:(room) {
        if (!mounted || selection.slots.contains(room.id.key)) return;
        final index = selection.slots.indexOf(key);
        if (index < 0 || index >= selection.count) return;
        if (_advances[key] != advance) return;
        _advances.remove(key);
        final previous = key;
        key = room.id.key;
        rooms[key] = room;
        mixer.setLevel(key,mixer.level(previous));
        _advances[key] = advance;
        final slots = [...selection.slots]..[index] = key;
        // Do not move focus or transfer the current audio owner.
        setState(() => selection = selection.copy(slots:slots));
        sync();
      },
      exhausted:() { if (mounted) notice(context,'本格没有可接替的在播房间'); },
    );
    return advance;
  }

  void _observe() {
    final keys = visible.toSet();
    _updateComments(keys);
    _sendSelection();
    for (final key in _advances.keys.where((k) => !keys.contains(k)).toList()) {
      _advances.remove(key)?.dispose();
    }
    for (final key in keys) {
      final session = mixer[key];
      if (session == null) continue;
      _advances.putIfAbsent(key,() => _makeAdvance(key)).observe(session);
    }
  }

  late final Mixer mixer = Mixer(s.catalog, store, s.player, () {
    if (mounted) {
      setState(() {});
      updateScreen();
      _observe();
    }
  }, software: s.software,maximum:_limit,retireDecoder:_handoff(s).retire);
  void updateScreen() => s.window.active(
    this,
    on: visible.any((id) => mixer[id]?.stage == Stage.playing),
    auto: false,
    awake: store.preference('keepOn') != false,
  );
  final rooms = <String, Room>{};
  final groups = <String, List<String>>{};
  late ViewingSelection selection;
  final focus = FocusNode(debugLabel: '多画面');
  Timer? hide, rotation, gainTimer;
  bool hidden = false;
  String? _mutedRoom;
  int fetch = 0;
  String? filter;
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
  final _rotationRules=<int,_SlotRule>{};
  double brightness = 1;
  String? get selected => selection.slots[selection.active];
  Iterable<String> get visible =>
      selection.slots.take(selection.count).whereType<String>();
  void group(String name, List<Room> list) {
    groups[name] = [for (final r in list) r.id.key];
    for (final room in list) {
      rooms[room.id.key] = room;
    }
  }

  @override
  void initState() {
    super.initState();
    _link = s.desktop?.createDisplayLink();
    group('关注', store.favorites);
    group('轮播列表', RoomQueue(store).read());
    group('历史记录', store.history);
    group('热门', []);
    group('网络电视', s.guide.channels);
    final previous=_loadMemory();
    if(store.preference(_planKey)==null && previous!=null) {
      _plan.fillAvailable=previous['fillAvailable']==true;
    }
    final saved = _tv?store.preference('tvMultiviewLayout'):previous?['layout']??store.preference('wallLayout');
    final layout = switch (saved) {
      'dual' => MatrixLayout.duo,
      'quad' => MatrixLayout.grid,
      _ => MatrixLayout.values.where((v) => v.name == saved).firstOrNull ??
          (_tv ? MatrixLayout.duo : MatrixLayout.grid),
    };
    if (_tv) vertical = false;
    selection = ViewingSelection(slots:List<String?>.filled(_limit,null),sound:-1,
        layout:MatrixLayout.duo,auxiliary:_plan.count,rail:_plan.railCount)
        .changeLayout(_tv && store.preference('tvWallOverlay')==true?MatrixLayout.overlay:layout);
    if(previous!=null) _offerLastWall(previous);
  }

  @override
  void dispose() {
    _closingWall=true;
    if(_memoryWrite!=null) _saveWall();
    hide?.cancel();
    rotation?.cancel();
    gainTimer?.cancel();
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

  void sync() {
    _rememberWall();
    _observe();
    updateScreen();
    final audio = selection.sound;
    unawaited(
      mixer.reconcile(visible.map((key) => rooms[key]!), {
        for (final id in visible)
          id: audio < 0 || (!mix && id != selection.slots[audio])
              ? 0
              : mixer.level(id),
      }),
    );
  }

  void change(ViewingSelection next) {
    if (!mounted) return;
    if (!next.full) {
      _immersive = false;
      _hoverBar = false;
    }
    if (next.layout != selection.layout) {
      final name = switch (next.layout) {
        MatrixLayout.grid => 'quad', MatrixLayout.duo => 'dual', _ => next.layout.name,
      };
      if (_tv) {
        if (next.layout != MatrixLayout.overlay) store.setPreference('tvMultiviewLayout',name);
        store.setPreference('tvWallOverlay',next.layout == MatrixLayout.overlay);
      } else {
        store.setPreference('wallLayout',next.layout.name);
        if (vertical) store.setPreference('wallVertical',false);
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
    if (hidden) setState(() => hidden = false);
    hide?.cancel();
    if (_inMenu || !selection.full || !(_tv || _autoHide || _immersive) || _hoverBar || _pressed.isNotEmpty) return;
    hide = Timer(Duration(seconds:_immersive ? 3 : 5), () {
      if (!mounted || _hoverBar || _pressed.isNotEmpty) return;
      if (ModalRoute.of(context)?.isCurrent != true) { wake(); return; }
      setState(() => hidden = true);
      focus.requestFocus();
    });
  }

  void mute() {
    if (selection.sound >= 0) {
      change(selection.copy(sound: -1));
      return;
    }
    final visible=selection.slots.take(selection.count).toList();
    final previous=_mutedRoom==null?-1:visible.indexOf(_mutedRoom);
    final candidate=previous>=0?previous:visible.indexWhere((v)=>v!=null);
    if (candidate >= 0) change(selection.copy(sound: candidate));
  }

  Future<void> browse(String name, {String? source}) async {
    _searchVersion++;
    currentGroup = name;
    final token = ++fetch;
    try {
      final list=await _sourceRooms(name,source:source);
      if(!mounted || token!=fetch) return;
      if(name=='热门') filter=source??filter??'bilibili';
      setState(()=>group(name,list));
    } catch (_) {
      if (mounted && token == fetch) notice(context, '频道读取失败，点来源可重试');
    }
  }


  int _searchVersion=0;
  Future<void> fromInput(String input) async {
    final version=++_searchVersion;
    final before=selection;
    final text=input.trim();
    if(text.isEmpty || text.length>16384) return;
    bool current()=>mounted && _searchVersion==version && identical(selection,before) &&
        ModalRoute.of(context)?.isCurrent==true;
    try {
      final room=text.contains('://')?await s.catalog.locate(text).timeout(const Duration(seconds:12)):
          s.catalog.identify(text);
      if(!current()) return;
      if(room==null || room.id.source=='file') {
        if(text.contains('://')) notice(context,'未识别该直播间链接');
        return;
      }
      _tuneSlot(before.active,room);
    } catch (_) {
      if(current()) notice(context,'链接解析失败，请稍后重试');
    }
  }

  void back() {
    if (selection.full) {
      change(selection.copy(full: false));
    } else {
      Navigator.pop(context);
    }
  }

  KeyEventResult onKey(FocusNode node, KeyEvent event) {
    final keys = HardwareKeyboard.instance;
    if (event is! KeyDownEvent || keys.isControlPressed || keys.isMetaPressed ||
        keys.isAltPressed || keys.isShiftPressed || ModalRoute.of(context)?.isCurrent != true ||
        _typing())
      return KeyEventResult.ignored;
    final key = event.logicalKey;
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
      wake();
      settings(_focusedSlot);
    } else if (hidden) {
      wake();
    } else {
      wake();
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  int _findSlot(Room candidate)=>selection.slots.take(selection.count).toList().indexWhere((key)=>
      key==candidate.id.key || key!=null && rooms[key]?.chatRoom==candidate.chatRoom);

  void _tuneSlot(int slot,Room candidate) {
    if (!mounted || slot<0 || slot>=selection.count) return;
    final here=_findSlot(candidate);
    if(here>=0) {
      change(selection.copy(active:here));
      return;
    }
    rooms[candidate.id.key]=candidate;
    change(selection.copy(active:slot).replace(candidate.id.key));
  }

  Future<_SlotChoice?> _chooseSlot(int slot) {
    final key=selected;
    hide?.cancel();
    return _roomSheet<_SlotChoice>(context,_WallChooser(
      s:s,slot:slot,open:selection.slots.take(selection.count).toList(),current:rooms[key],
      level:key==null ? 0.0 : mixer.level(key),volume:(value) {
        if(!mounted || key==null || selection.slots[slot]!=key) return;
        mixer.setLevel(key,value);
        gainTimer??=Timer(const Duration(milliseconds:50),() {
          gainTimer=null;
          if(mounted) sync();
        });
      }),width:448,label:'关闭选台');
  }

  Future<void> _commentScope(BuildContext ctx) async {
    if(!_onPicture(store)) { notice(ctx,'请先在弹幕设置中开启画面弹幕'); return; }
    final options=[_CommentScope.none,_CommentScope.active,_CommentScope.audible,_CommentScope.all,
      if (_scope==_CommentScope.custom) _CommentScope.custom];
    final n=await _systemChoice(ctx,_tv,ClientWords.of(ctx,'弹幕范围'),
      [for (final entry in options) ClientWords.of(ctx,entry.label)],
      selected:options.indexOf(_scope));
    if (n==null || !ctx.mounted || !mounted || options[n]==_scope) return;
    setState(() {
      _scope=options[n];
      _enabled.clear();
    });
    _updateComments(visible.toSet());
    _rememberWall();
  }

  Future<void> settings([int? index]) async {
    if(_tv && (_inMenu || ModalRoute.of(context)?.isCurrent!=true)) return;
    if (index != null && index >= 0 && index < selection.count) {
      change(selection.copy(active:index));
    }
    if(_tv) { await _tvActions(); return; }
    if (index!=null) {
      final slot=selection.active;
      final before=selection;
      final choice=await _chooseSlot(slot);
      if (!mounted) return;
      wake();
      if(!identical(selection,before)) return;
      if (choice==null) return;
      if (choice.room case final candidate?) { _tuneSlot(slot,candidate); return; }
      if (!choice.options) return;
    }
    await _slotSettings();
  }

  Future<void> _slotPlayback(int slot,String key,WatchSession session,bool quality) async {
    bool current()=>mounted && slot<selection.count && selection.slots[slot]==key &&
        identical(mixer[key],session);
    if(!current()) return;
    hide?.cancel();
    try {
      await _choosePlayback(context,s,session,quality:quality,current:current,
        prefix:'画面 '+(slot+1).toString()+' · ',retry:() {
          _advances[key]?.reset();
          return session.retry();
        });
    } finally {
      if(mounted) { wake(); _observe(); }
    }
  }

  Future<void> _slotSettings() async {
    final id = selected;
    final session = id == null ? null : mixer[id];
    hide?.cancel();
    await showModalBottomSheet<void>(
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

          Widget option(
            String key,
            String label,
            bool checked,
            ValueChanged<bool> f,
          ) => SwitchListTile(
            title: Text(label),
            value: checked,
            onChanged: (v) => edit(() {
              f(v);
              store.setPreference(key, v);
            }),
          );
          return ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * .78,
            ),
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  leading:const Icon(Icons.subtitles_outlined),
                  title:const AstraText('多画面弹幕样式'),
                  subtitle:Text(_ink==null?'跟随直播间设置':'多画面独立样式'),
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
                  leading: const Icon(Icons.live_tv),
                  title: Text(
                    '第 ' + (selection.active + 1).toString() + ' 格换台',
                  ),
                  subtitle: Text(id == null ? '尚未选台' : rooms[id]!.name),
                  onTap: () {
                    Navigator.pop(ctx);
                    unawaited(settings(selection.active));
                  },
                ),
                ListTile(
                  leading:const Icon(Icons.add_link),title:const Text('通过链接或手机输入换台'),
                  onTap:() async {
                    final slot=selection.active;
                    Navigator.pop(ctx);
                    final room=await _enterLink(context,s,slot:slot);
                    if (!mounted || room==null || slot>=selection.count) return;
                    _tuneSlot(slot,room);
                  }),
                if (session != null) ...[
                  if (session.stage == Stage.playing || session.stage == Stage.paused)
                    ListTile(
                      title:Text(session.stage == Stage.paused ? '继续播放本格' : '暂停本格'),
                      leading:Icon(session.stage == Stage.paused ? Icons.play_arrow : Icons.pause),
                      onTap:() { Navigator.pop(ctx); unawaited(session.toggle()); },
                    ),
                  if (id != null) ...[
                    if (s.chat.containsKey(rooms[id]!.id.source))
                      SwitchListTile(
                        title:const Text('本格弹幕'),
                        subtitle:Text(_onPicture(store)?'跟随房间移动，关闭后断开弹幕连接':'请先在弹幕设置中开启画面弹幕'),
                        value:_onPicture(store) && _commentsFor(id),
                        onChanged:!_onPicture(store)?null:(v) {
                          if (!visible.contains(id)) return;
                          setState(()=>_setSlotChat(id,v));
                          _updateComments(visible.toSet());
                          _rememberWall();
                          draw((){});
                        },
                      ),
                    ListTile(
                      leading:const Icon(Icons.aspect_ratio),
                      title:const Text('本格画面比例'),
                      subtitle:Text(_fitModes[_fits[selection.active]]??'跟随全局'),
                      onTap:() async {
                        await _chooseFit(ctx,selection.active);
                        if(ctx.mounted) draw((){});
                      }),
                    ListTile(
                      title:const Text('仅收听本格'),leading:const Icon(Icons.volume_up),
                      onTap:() {
                        Navigator.pop(ctx);
                        mix = false;
                        store.setPreference('mixAudio',false);
                        change(selection.copy(sound:selection.active));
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
                  _RecordAction(s, session, row: true),
                  ListTile(
                    leading: const Icon(Icons.refresh),
                    title: const AstraText('重新连接'),
                    onTap: () {
                      Navigator.pop(ctx);
                      _advances[id]?.reset();
                      unawaited(session.retry());
                    },
                  ),
                  if(id!=null && session.info!=null)
                    for(final quality in [true,false])
                      ListTile(
                        title:Text(quality?'画质':'播放线路'),
                        leading:Icon(quality?Icons.hd_outlined:Icons.alt_route),
                        trailing:const Icon(Icons.chevron_right),
                        onTap:() {
                          Navigator.pop(ctx);
                          unawaited(_slotPlayback(selection.active,id,session,quality));
                        },
                      ),
                  ListTile(
                    title: Text(
                      '本格音量  ' + mixer.level(id!).round().toString() + '%',
                    ),
                    subtitle: Slider(
                      value: mixer.level(id),
                      max: 100,
                      onChanged: (v) => edit(() => mixer.setLevel(id, v)),
                    ),
                  ),
                ],
                if (_link != null)
                  ListTile(leading:const Icon(Icons.connected_tv),title:const Text('选择联动显示器'),
                    subtitle:const Text('工具栏单击开关，右键或长按重新选择'),
                    onTap:() { Navigator.pop(ctx); unawaited(_project(choose:true)); }),
                option('mixAudio', '同时播放各格声音', mix, (v) => mix = v),
                option('wallLabels', '显示格号和主播名', labels, (v) => labels = v),
                ListTile(leading:const Icon(Icons.layers_outlined),title:const Text('主辅叠加与画面标题'),
                  onTap:(){Navigator.pop(ctx);unawaited(_editPlan());}),
                option('wallFill','所有画面铺满',fill,(v) { fill = v; _fits.clear(); }),
                ListTile(
                  title:const Text('显示模式'),
                  subtitle:Text(_immersive?'沉浸':selection.full?'全屏':'常规'),
                  onTap:() { Navigator.pop(ctx); unawaited(_displayMode()); },
                ),
                option('multiviewAutoHideControls','全屏控件自动隐藏',_autoHide,(v) => _autoHide = v),
                ListTile(title:const Text('全屏控件位置'),
                  trailing:DropdownButton<String>(
                    value:_corner,
                    items:[for (final e in _corners.entries)
                      DropdownMenuItem(value:e.key,child:Text(e.value.$2))],
                    onChanged:(v) {
                      if (v == null) return;
                      edit(() { _corner = v; store.setPreference('multiviewControlsCorner',v); });
                    },
                  ),
                ),
                ListTile(
                  title: const Text('画面亮度'),
                  subtitle: Slider(
                    value: brightness,
                    min: .25,
                    max: 1,
                    onChanged: (v) => edit(() => brightness = v),
                  ),
                ),
                ListTile(
                  title: const Text('热门来源'),
                  trailing: DropdownButton<String>(
                    value: filter ?? 'bilibili',
                    items: [
                      for (final site in s.catalog.all)
                        if (site.capabilities.contains(Capability.directory) &&
                            site.id != 'iptv')
                          DropdownMenuItem(
                            value: site.id,
                            child: Text(site.title),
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
                  title:const Text('播放失败自动换台'),
                  subtitle:const Text('仅替换故障格子，保留声音与焦点'),
                  onTap:() async {
                    Navigator.pop(ctx);
                    await _failureOptions();
                  },
                ),
                ListTile(
                  title:const Text('定时轮播'),
                  subtitle:Text(rotating?'每 $period 秒切换 · 逐格设置来源和顺序':'尚未开启 · 逐格设置来源和顺序'),
                  trailing:const Icon(Icons.chevron_right),
                  onTap:() {
                    Navigator.pop(ctx);
                    unawaited(_editRotation());
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
    if (mounted) { wake(); _observe(); }
  }

  void _slide(int slot,bool left,double delta) {
    if (slot < 0 || slot >= selection.count) return;
    final key = selection.slots[slot];
    if (left) {
      setState(() => brightness = (brightness + delta).clamp(.25,1.0).toDouble());
    } else if (key != null) {
      mixer.setLevel(key,mixer.level(key) + delta * 100);
      if (selection.sound >= 0 && (mix || selection.sound == slot)) {
        gainTimer ??= Timer(const Duration(milliseconds:50),() {
          gainTimer = null;
          if (mounted) sync();
        });
      } else {
        change(selection.copy(sound:slot));
      }
    }
    wake();
  }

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
          if (device != null)
            s.display(device,_fitFor(index)),
          if (_chat[id] case final comments?)
            ClipRect(child:_FlightCanvas(
              key:ValueKey(comments),input:comments.input.stream,covers:s.covers,family:s.activeFont(true),
              preferences:store,running:session?.stage == Stage.playing ||
                  session?.stage==Stage.paused && store.preference('danmakuPausedBehavior')=='continue',floating:false,
              size:compact?math.min(12.0,ink.size):ink.size,
              speed:ink.speed,opacityOverride:_ink?.opacity,areaLimit:1,
            )),
          if (session?.stage == Stage.failed)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  session?.problem?.description ?? '长按重试',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
            )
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

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !selection.full,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && selection.full) back();
    },
    child: Focus(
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
          child: Scaffold(body:MultiRoomPanel(
            television:_tv,plan:_plan,onPlan:_editPlan,
            televisionFrame:_tv?_tvFrame:null,focusRevision:_focusRevision,
            onComments:_editWallChat,onMode:_displayMode,
            chatActive:_onPicture(store) && _scope!=_CommentScope.none,
            onTools:_tools.requestFocus,
            record:selected!=null && mixer[selected!]!=null?
                _RecordAction(s,mixer[selected!]!,toolbar:true):null,
            onFocused:(i) => _focusedSlot = i,
            corner:_corners[_corner]!.$1,
            autoHide:_autoHide || _immersive,
            onHoverBar:(on) { _hoverBar = on; if (mounted) wake(); },
            onSlide:_slide,
            projecting:_projecting,
            onProjection:_link == null ? null : () => _project(),
            pickDisplay:_link == null ? null : () => _project(choose:true),
            value: selection,
            onChange: change,
            video: video,
            sources: groups,
            catalogue: [
              for (final r in rooms.values)
                Channel(
                  r.id.key,
                  r.name,
                  r.title.isEmpty ? r.name : r.title,
                  visiblePreview: _VisibleCover(s.covers,r.cover,160),
                  description: r.id.source == 'direct' ? r.name : r.id.value,
                  live: r.status == Broadcast.live,
                ),
            ],
            onBack: back,
            onSettings: settings,
            onSlotMenu: settings,
            onSource: browse,
            onEditSearch:()=>_searchVersion++,onLink:fromInput,
            immersive: hidden,
            mixed: mix,
            vertical: vertical,
            obscureLabels: !labels,
          )),
        ),
      ),
    ),
  );
}

/// Subscriptions follow the identity of the channel, never its position.
final class _RoomComments {
  final RoomId id;
  _RoomComments(this.id,LiveChat source,Library store) {
    void feed(ChatEvent e) { if (!input.isClosed) input.add((e,null)); }
    session = ChatSession(() {},(_) {},capacity:60,showEvent:feed,retract:feed,
        flyGifts:()=>store.preference('danmakuShowGifts')==true,
        preferences:store,filter:ChatFilter(store));
    session.attach(id,source);
  }
  final input = StreamController<_ChatPaint>.broadcast();
  late final ChatSession session;
  void dispose() {
    session.close();
    unawaited(input.close());
  }
}
