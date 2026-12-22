import 'dart:async';
import 'projection.dart';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/widgets.dart' show AppLifecycleListener, WidgetsBinding, WidgetsBindingObserver;

import 'package:flutter/services.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding,SchedulerPhase;
import 'package:astra_application/astra_application.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:nativeapi/nativeapi.dart' as native;
import 'package:tray_manager/tray_manager.dart' show ImageAsset;
import 'package:window_manager/window_manager.dart' show SizeToNative,RectToNative,RectangleToRect;

final class DesktopShell implements DesktopHost,DesktopSessionMonitor,LocalizedTray,DesktopCloseFeedback,DesktopVideoRelease {
  DesktopShell._(this._window,this.store,this.recorder);
  final native.Window _window;
  final Library store;
  final Recorder recorder;
  static const _channel=MethodChannel('astra/desktop');
  final _manager=native.WindowManager.instance;
  Timer? _settle;
  bool _closing=false,_asking=false,_maxBeforeVideo=false;
  bool _transition=false,_inSystem=false;
  final _captions=Map<Object,String>.identity();
  bool _captionQueued=false;
  String? _relocated;
  Rect? _resetSmallBounds;
  bool _mainPinned=false;
  bool _hiddenMaximized=false;
  bool _macHidePending=false;
  int _hideEpoch=0;
  _TrayDisplay _trayDisplay=const _TrayDisplay(16,16,null);

  // Request shell metrics while the window is being attached, without
  // delaying its first frame or overwriting an already active tray.
  Future<void> _prepareTrayMetrics() async {
    final display=await _TrayDisplay.read();
    if (display!=null && !_released && !_closing && _awaitingHome && _tray==null) {
      _trayDisplay=display;
    }
  }

  @override
  String? takeRelocation() {
    final note=_relocated;
    _relocated=null;
    return note;
  }

  @override
  bool get pinned=>_mainPinned;
  @override
  bool setPinned(bool yes) {
    if (_released || _closing || miniature || _transition) return false;
    try {
      _window.isAlwaysOnTop=yes;
      _mainPinned=yes;
      return true;
    } catch (_) {return false;}
  }

  @override
  void caption(Object owner,String? label) {
    if (_released || _closing) return;
    if (label==null) {
      if (_captions.remove(owner)==null) return;
    } else {
      final trimmed=label.replaceAll(RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]'),' ').trim();
      final text=String.fromCharCodes(trimmed.runes.take(96));
      if (_captions[owner]==text) return;
      if (!_captions.containsKey(owner)) _videoOwner++;
      _captions[owner]=text;
    }
    // Register ownership synchronously, even in initState. Coalesce native
    // title changes until the route handoff and its build have finished.
    if (_captionQueued) return;
    _captionQueued=true;
    scheduleMicrotask(() {
      _captionQueued=false;
      if (_released || _closing) return;
      final current=_captions.values.lastOrNull;
      try {
        _window.title=current==null || current.isEmpty?'PureLive Astra':current+' - PureLive Astra';
      } catch (_) { /* A compositor may own the caption. */ }
    });
  }

  @override
  void releaseVideo(Object owner) {
    if (_released || _closing) return;
    final active=identical(_captions.keys.lastOrNull,owner);
    caption(owner,null);
    if (active) restoreVideo();
  }

  Rect? _beforeVideo;
  native.ListenerId? _subscription;
  AppLifecycleListener? _exitListener;
  Future<AppExitResponse>? _exitRequest;
  StreamSubscription<void>? _changes;
  _Tray? _tray;
  TrayLabels _labels=(show:'显示 PureLive',hide:'隐藏窗口',recordings:'录制中心',
      exit:'退出 PureLive',count:'{count} 路录制中');

  @override
  void updateTrayLabels(TrayLabels labels) {
    if (_released || _closing || secondary || labels==_labels) return;
    _labels=labels;
    _tray?.refreshLabels();
  }
  @override
  Future<CloseChoice> Function(bool exiting)? confirm;
  void Function(CloseChoice)? _acceptedChoice;
  @override
  set closeApplied(void Function(CloseChoice)? value) { _acceptedChoice=value; }
  void Function(CloseChoice)? _pendingMinimize;
  Timer? _minimizeDeadline;
  bool? _sessionLocked;
  @override
  bool? get sessionLocked=>_sessionLocked;
  @override
  void Function()? sessionChanged;

  bool _presentationHidden=false;
  @override
  bool get playbackHidden=>_presentationHidden;
  void _visibility(bool hidden) {
    if (_released || _closing || hidden==_presentationHidden) return;
    _presentationHidden=hidden;
    sessionChanged?.call();
    modeChanged?.call(hidden?WindowMode.minimized:WindowMode.restored);
  }
  void _clearMinimize() {
    _minimizeDeadline?.cancel();
    _minimizeDeadline=null;
    _pendingMinimize=null;
  }
  void _didMinimize() {
    _macHidePending=false;
    final notify=_pendingMinimize;
    _clearMinimize();
    notify?.call(CloseChoice.minimize);
    _visibility(true);
  }
  void _hostHidden() {
    if (!_retired() && (!_isVisible() || _isMinimized())) _didMinimize();
  }
  void _hostShown() {
    if (!_retired() && _isVisible(fallback:false) && !_isMinimized()) {
      _hiddenMaximized=false;
      _visibility(false);
    }
  }
  @override
  void Function()? records;
  @override
  void Function(WindowMode mode)? modeChanged;
  @override
  bool get traySupported=>_tray!=null && !Platform.isLinux;
  static const _role='PURELIVE_ASTRA_WINDOW';
  static const _media='PURELIVE_ASTRA_ITEM';
  static bool get playbackWindow=>(Platform.isWindows || Platform.isLinux || Platform.isMacOS) &&
      Platform.environment[_role]=='playback';
  @override bool get secondary=>playbackWindow;
  @override bool get supportsMenuIcon=>Platform.isMacOS && !secondary;

  native.LaunchAtLogin? _loginItem;
  bool _released=false;
  native.LaunchAtLogin? _login() {
    if (_released || secondary || !recorder.owner) return null;
    if (_loginItem!=null) return _loginItem;
    if (!native.LaunchAtLogin.isSupported()) return null;
    // The bundle owns the macOS login item. On Windows/Linux the new client
    // must not take over the previous stable installation's startup entry.
    return _loginItem=Platform.isMacOS?native.LaunchAtLogin.create():
        native.LaunchAtLogin.createWithIdAndDisplayName(
          'com.mystyle.purelive.astra','PureLive Astra');
  }

  @override
  bool? get launchAtLogin {
    try { return _login()?.isEnabled; } catch (_) { return null; }
  }

  @override
  void changeLoginLaunch(bool enabled) {
    // Only a direct user action reaches this path. Never register on app
    // launch, profile import, or while opening a playback-only window.
    const unavailable=Failure(Problem.unavailable,'当前系统暂不支持管理登录启动');
    const failed=Failure(Problem.unavailable,'登录启动状态未确认，请在系统启动项中检查 PureLive Astra');
    try {
      final item=_login();
      if (item==null) throw unavailable;
      if (item.isEnabled!=enabled) {
        if (enabled && !Platform.isMacOS &&
            !item.setProgram(Platform.resolvedExecutable,const <String>[])) throw failed;
        final accepted=enabled?item.enable():item.disable();
        if (!accepted || item.isEnabled!=enabled) {
          if (enabled && Platform.isMacOS) {
            throw const Failure(Problem.unavailable,'请在系统设置的登录项中允许 PureLive Astra，然后返回查看状态');
          }
          throw failed;
        }
      }
      try {
        store.setPreference('enableStartUp',enabled);
      } catch (_) {
        throw const Failure(Problem.unavailable,'系统已更新登录项，本机偏好写入失败');
      }
    } on Failure {
      rethrow;
    } catch (_) {
      throw failed;
    }
  }

  static bool _shareable(RoomId id)=>!const {'file','direct','iptv','shelf'}.contains(id.source) &&
      RegExp(r'^[a-zA-Z0-9_~.:-]{1,128}$').hasMatch(id.value);

  static Room? openingRoom(Catalog catalog) {
    if (!playbackWindow) return null;
    final data=Platform.environment[_media];
    if (data==null || data.isEmpty || data.length>384) return null;
    try {
      final tuple=jsonDecode(data);
      if (tuple is! List || tuple.length!=2 || tuple.first is! String || tuple.last is! String) return null;
      final key=RoomId(tuple.first as String,tuple.last as String);
      if (!_shareable(key)) return null;
      catalog.lookup(key.source,Capability.playback);
      return Room(key,name:key.value,title:'',status:key.source=='replay'?Broadcast.replay:Broadcast.unknown);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> newWindow({Room? room}) async {
    if (_closing || store.preference('enableNewWindowPlay')==false) return;
    final id=room?.id;
    if (id!=null && !_shareable(id)) {
      throw const Failure(Problem.unsupported,'该类型仅支持在当前窗口中打开');
    }
    await Process.start(Platform.resolvedExecutable,const [],mode:ProcessStartMode.detached,
      environment:{_role:'playback',_media:id==null?'':jsonEncode([id.source,id.value])});
  }

  @override
  bool get systemFull=>_inSystem;
  @override
  bool miniature=false;

  String? _program(String path) {
    if(path.isEmpty || path.contains('\u0000') || path.contains('\n') || path.contains('\r')) return null;
    final normalized=path.replaceAll('\\','/');
    if (Platform.isWindows ? !RegExp(r'^[a-zA-Z]:/').hasMatch(normalized) :
        !normalized.startsWith('/')) return null;
    final file=normalized.split('/').last.toLowerCase();
    for(final kind in const ['mpv','vlc']) {
      if(file==(Platform.isWindows?kind+'.exe':kind)) return kind;
    }
    return null;
  }

  @override
  Future<List<String>> mediaPrograms() async {
    final results=<String>[];
    final saved=store.preference('externalPlayerExecutablePath');
    final paths=<String>{
      if (saved is String && _program(saved)==store.preference('externalPlayerKind')) saved,
      if (Platform.isWindows)
        for(final root in ['ProgramFiles','ProgramFiles(x86)','LOCALAPPDATA'])
          if (Platform.environment[root] case final directory?) ...[
            directory+r'\VideoLAN\VLC\vlc.exe',directory+r'\mpv\mpv.exe',
            directory+r'\Programs\mpv\mpv.exe',
          ],
      if(Platform.isMacOS) ...[
        '/Applications/VLC.app/Contents/MacOS/VLC','/Applications/mpv.app/Contents/MacOS/mpv',
        '/opt/homebrew/bin/mpv',
      ],
      if(!Platform.isWindows)
        for(final dir in ['/usr/bin','/usr/local/bin','/snap/bin'])
          for(final name in ['mpv','vlc']) dir+'/'+name,
    };
    for(final path in paths) {
      if (_program(path)!=null && await File(path).exists()) results.add(path);
    }
    return results;
  }

  @override
  Future<String?> chooseMediaProgram() async {
    final picked=await FilePicker.pickFiles(dialogTitle:'选择 mpv 或 VLC 可执行文件');
    var path=picked.firstOrNull?.path;
    if (path==null) return null;
    if (Platform.isMacOS && path.endsWith('.app')) {
      path+='/Contents/MacOS/'+(path.endsWith('VLC.app')?'VLC':'mpv');
    }
    if (_program(path)==null || !await File(path).exists()) {
      throw const Failure(Problem.unsupported,'请选择已安装的 mpv 或 VLC 主程序');
    }
    return path;
  }

  @override
  Future<void> openMediaProgram(String path,Line line) async {
    final kind=_program(path);
    if (kind==null || !await File(path).exists()) throw const Failure(Problem.unavailable,'播放器已移除，请重新选择');
    final address=line.uri;
    if (line.needsAssembly || address.userInfo.isNotEmpty || line.lease!=null ||
        (address.scheme!='file' && !Station.isMediaUri(address)) ||
        line.headers.keys.any((k)=>const {'cookie','authorization','proxy-authorization'}.contains(k.toLowerCase()))) {
      throw const Failure(Problem.unsupported,'当前线路依赖客户端会话，请使用内置播放');
    }
    if (address.scheme=='file' && address.host.isNotEmpty) {
      throw const Failure(Problem.unsupported,'请选择本机媒体文件');
    }
    final flags=<String>[];
    for (final h in line.headers.entries) {
      final name=h.key.toLowerCase(),value=h.value;
      if(value.contains(RegExp(r'[\x00-\x1f]')) || value.length>1024) continue;
      if (name=='user-agent') flags.add((kind=='mpv'?'--user-agent=':'--http-user-agent=')+value);
      if (name=='referer') {
        final ref=Uri.tryParse(value);
        if (ref!=null && const {'https','http'}.contains(ref.scheme) &&
            ref.host.isNotEmpty && ref.userInfo.isEmpty && !ref.hasQuery && !ref.hasFragment) {
          flags.add((kind=='mpv'?'--referrer=':'--http-referrer=')+ref.toString());
        }
      }
    }
    // Keep the media address out of process arguments and persistent playlists.
    final child=await Process.start(path,kind=='mpv'
        ? ['--no-terminal','--no-config','--force-window=yes',...flags,'--playlist=-']
        : ['--no-one-instance','--play-and-exit','--no-media-library',...flags,'fd://0']);
    unawaited(child.stdout.drain<void>().catchError((Object _) {}));
    unawaited(child.stderr.drain<void>().catchError((Object _) {}));
    child.stdin.add(utf8.encode('#EXTM3U\n'+address.toString()+'\n'));
    await child.stdin.close().timeout(const Duration(seconds:3));
    final exited=await child.exitCode.timeout(const Duration(milliseconds:550),onTimeout:()=>-10000);
    if(exited!=-10000 && exited!=0) throw const Failure(Problem.decoder,'外部播放器未能打开当前线路');
    store.setPreference('externalPlayerKind',kind);
    store.setPreference('externalPlayerExecutablePath',path);
  }

  final _shortcuts=<Object>{};
  @override
  void playbackKeys(Object scope,bool enabled) {
    if (!Platform.isWindows) return;
    final before=_shortcuts.isNotEmpty;
    if (enabled) { _shortcuts.add(scope); } else { _shortcuts.remove(scope); }
    if (before!=_shortcuts.isNotEmpty) unawaited(_setInput(_shortcuts.isNotEmpty));
  }
  Future<void> _setInput(bool enabled) async {
    try { await _channel.invokeMethod<void>('playbackKeys',enabled); }
    catch (_) { /* Leave keyboard handling with Flutter on unsupported hosts. */ }
  }

  ProjectionBridge? _link;
  @override
  DisplayLink createDisplayLink() {
    unawaited(_link?.disconnect());
    return _link = ProjectionBridge(_window);
  }

  static Future<DesktopShell?> attach(Library store,Recorder recorder) async {
    if (!(Platform.isWindows || Platform.isMacOS || Platform.isLinux)) return null;
    if (Platform.isWindows) _watchFirstFrame();
    DesktopShell? shell;
    try {
      final target=await currentHostWindow();
      if (target==null) return null;
      final live=DesktopShell._(target,store,recorder);
      shell=live;
      live._restoreBounds();
      // Only the window wrapper receives cancelable close requests. It
      // also forwards the manager's geometry, focus and full-screen events.
      // Win32 already owns WM_CLOSE in its runner, so observe geometry only.
      live._subscription=Platform.isWindows
          ?live._manager.addListener(live._event):target.addListener(live._event);
      if (!Platform.isWindows) {
        live._exitListener=AppLifecycleListener(onExitRequested:live._exitRequested,
            onHide:live._hostHidden,onShow:live._hostShown);
      }
      if (Platform.isWindows) {
        _channel.setMethodCallHandler((call) async {
          if (call.method=='sessionLocked') {
            final locked=call.arguments!=false;
            if (!live._released && live._sessionLocked!=locked) {
              live._sessionLocked=locked;
              live.sessionChanged?.call();
            }
          } else if (call.method=='trayEnvironmentChanged') {
            live._tray?.refreshEnvironment();
          } else if (call.method=='taskbarCreated') {
            live._taskbarCreated();
          } else if (call.method=='sessionEnd') {
            unawaited(live._finish(system:true));
          } else if (call.method=='setupExit') {
            unawaited(live._ask(true));
          } else if (call.method=='close') {
            unawaited(live._ask(false));
          } else {
            throw MissingPluginException();
          }
        });
        // A lock event delivered during attach supersedes the initial reply.
        try {
          final locked=await _channel.invokeMethod<bool>('watchSession');
          live._sessionLocked??=locked;
        } on MissingPluginException {
          // Older runners use the conservative inactive policy.
        } on PlatformException {
          // The session manager may not be ready during sign-in.
        }
        if (!live.secondary) unawaited(live._prepareTrayMetrics());
        final maximize = !live.secondary && store.preference('rememberWindowGeometry') != false &&
            store.preference('desktop.max') == true;
        live._nativeLayout = await _channel.invokeMethod<bool>('ready',maximize) == true;
      }
      return live;
    } catch (_) {
      shell?._release();
      return null;
    }
  }

  static bool _watchingFrame=false;
  static void _watchFirstFrame() {
    if (_watchingFrame) return;
    _watchingFrame=true;
    unawaited(_reportFirstFrame());
  }
  static Future<void> _reportFirstFrame() async {
    // A post-frame callback confirms submission, not rasterization. Never
    // block runApp, launch error handling or tray setup on GPU progress.
    try {
      await WidgetsBinding.instance.waitUntilFirstFrameRasterized;
      await _channel.invokeMethod<void>('firstRasterized');
    } catch (_) { /* Older runners may not need a rasterization signal. */ }
  }

  static Future<void> presentContent(bool refreshed) async {
    if (!Platform.isWindows) return;
    // The launch error page can mount before a library or shell exists.
    _watchFirstFrame();
    try {
      await _channel.invokeMethod<void>(refreshed?'firstData':'homeFrame');
      // A quiet welcome or error page may have no further animation. Give
      // the newly armed native callback a frame for this content phase.
      WidgetsBinding.instance.scheduleFrame();
    } catch (_) { /* Presentation hints never block the client. */ }
  }

  bool _nativeLayout = false;
  bool _awaitingHome = true;
  Rect? _pendingPlacement;
  Future<void> afterFrame() async {
    if (_retired() || !_awaitingHome) return;
    final placement=_pendingPlacement;
    if (placement!=null) {
      // GTK measures the header only after mapping the first Flutter frame.
      // Before that, setting outer bounds resizes the content instead and
      // adds another title bar to the saved height on every launch.
      try {
        final mapped=await waitForDesktopWindow(
            ()=>_window.isVisible && _window.bounds.height>_window.contentSize.height,
            retired:_retired);
        if (_retired() || !_awaitingHome) return;
        if (mapped && !_window.isMinimized && !_window.isFullScreen && !miniature) {
          _window.bounds=placement.toNative();
        }
      } catch (_) { /* A window manager may own initial placement. */ }
      _pendingPlacement=null;
    }
    if (_retired() || !_awaitingHome) return;
    _awaitingHome = false;
    if (!secondary && !_nativeLayout && store.preference('rememberWindowGeometry')!=false && store.preference('desktop.max')==true) {
      try { _window.maximize(); } catch (_) {}
    }
    if (secondary) return;
    _restoreTray();
    _changes=recorder.changes.listen((_)=>_updateCount());
  }

  // Explorer can be unavailable on first launch without a subsequent
  // TaskbarCreated message. Reuse the finite retry schedule, including when
  // a cancelled exit interrupted repairs or temporarily removed the icon.
  void _restoreTray() {
    if (secondary || _awaitingHome || _closing || _released ||
        (supportsMenuIcon && store.preference('showMenuBarIcon')==false)) return;
    final existing=_tray;
    if (existing==null) {
      if (!_showTray() && Platform.isWindows) _taskbarCreated();
    } else if (Platform.isWindows) {
      if (!existing.ensureVisible()) {
        _taskbarCreated();
      } else {
        existing.refreshEnvironment(immediate:true);
      }
    }
  }

  Timer? _rebuildTray;
  void _taskbarCreated({int attempt=0}) {
    final previous=_tray;
    if (!Platform.isWindows || _awaitingHome || _closing || _released || secondary) return;
    _rebuildTray?.cancel();
    // The native watcher may have restored this entry already. Retain its
    // callback identity and menu when Explorer accepts a visibility update.
    // Also handle starting the client before Explorer was ready.
    final delay=attempt==0?const Duration(milliseconds:250)
        :Duration(milliseconds:1000*attempt);
    _rebuildTray=Timer(delay,() {
      _rebuildTray=null;
      if (_closing || _released || !identical(previous,_tray)) return;
      if (previous!=null && previous.ensureVisible()) {
        previous.recording(recorder.activeRecordingCount,force:true);
        previous.refreshEnvironment(immediate:true);
        return;
      }
      _tray=null;
      try { previous?.dispose(); } catch (_) {}
      if (!_showTray()) {
        if (!_isVisible(fallback:false)) show();
        if (attempt<2) _taskbarCreated(attempt:attempt+1);
      }
    });
  }

  bool _showTray() {
    if (_tray!=null) return true;
    try {
      _tray=_Tray(this);
      _tray!.start(recorder.activeRecordingCount);
      return true;
    } catch (_) {
      final failed=_tray;
      _tray=null;
      try { failed?.dispose(); } catch (_) {}
      return false;
    }
  }

  @override
  bool setMenuIcon(bool visible) {
    if (!supportsMenuIcon || _closing || _released) return false;
    if (visible && !_showTray()) return false;
    if (!visible) {
      if (_macHidePending || !_isVisible(fallback:false) || _isMinimized()) show();
      // Never remove the only route back to the window on a failed show.
      if (!_isVisible(fallback:false) || _isMinimized()) return false;
      _tray?.dispose();
      _tray=null;
    }
    store.setPreference('showMenuBarIcon',visible);
    return true;
  }
  void _updateCount() {
    _tray?.recording(recorder.activeRecordingCount);
  }
  void _event(native.WindowEvent event) {
    if (_released || event.windowId!=_window.id) return;
    if (event is native.WindowClosedEvent) {
      _videoOwner++;
      if (!_closing) {
        _closing=true;
        scheduleMicrotask(_release);
      }
      return;
    }
    if (event is native.WindowCloseRequestedEvent) {
      if (Platform.isWindows || !event.request.isCancelable) return;
      // Cancel while the borrowed request is valid. A second close during
      // recorder finalization must not destroy the engine underneath it.
      event.request.cancel();
      if (!_asking && !_closing) scheduleMicrotask(()=>_ask(false));
      return;
    }
    if (_closing) return;
    if (event is native.WindowScaleFactorChangedEvent && Platform.isWindows) {
      _tray?.refreshEnvironment();
    }
    if (event is native.WindowMinimizedEvent) _didMinimize();
    if (event is native.WindowRestoredEvent || event is native.WindowMaximizedEvent ||
        event is native.WindowFocusedEvent) _hostShown();
    if (event is native.WindowEnteredFullScreenEvent) {
      _reportFullscreen(true);
    } else if (event is native.WindowExitedFullScreenEvent) {
      _reportFullscreen(false);
      if (_macHidePending) _hostHidden();
    } else if (event is native.WindowMovedEvent || event is native.WindowResizedEvent ||
        event is native.WindowRestoredEvent || event is native.WindowMaximizedEvent) {
      _settle?.cancel();
      _settle=Timer(const Duration(milliseconds:420),_remember);
    }
  }

  static DesktopMonitor? _display(Rect box,List<DesktopMonitor> screens,{String? preferred}) {
    DesktopMonitor? active;
    var overlap=0.0;
    for(final screen in screens) {
      if (preferred!=null && preferred==screen.id) return screen;
      final common=screen.work.intersect(box);
      if (!common.isEmpty && common.width*common.height>overlap) {
        overlap=common.width*common.height;
        active=screen;
      }
    }
    return active??screens.where((e)=>e.primary).firstOrNull??screens.firstOrNull;
  }

  static Rect _reachable(Rect box,{required bool small,String? preferred,bool offscreenOnly=false,bool centered=false}) {
    final area=_display(box,desktopMonitors(),preferred:preferred)?.work;
    if (area==null || offscreenOnly && area.overlaps(box)) return box;
    final w=math.min(area.width,math.max(small?240.0:440.0,box.width));
    final h=math.min(area.height,math.max(small?135.0:320.0,box.height));
    final center=centered || !area.overlaps(box);
    final left=center?area.center.dx-w/2:box.left;
    final top=center?area.center.dy-h/2:box.top;
    return Rect.fromLTWH(left.clamp(area.left,math.max(area.left,area.right-w)).toDouble(),
        top.clamp(area.top,math.max(area.top,area.bottom-h)).toDouble(),w,h);
  }

  double _number(String name,double fallback) {
    final value=store.preference(name);
    return value is num && value.isFinite && value.abs()<100000 ? value.toDouble():fallback;
  }
  void _restoreBounds() {
    _window.minimumSize=const Size(440,320).toNative();
    final initial=_window.bounds.toRect();
    final fixed=secondary || store.preference('rememberWindowGeometry')==false;
    final target=_startupBounds(initial,fixed);
    if (Platform.isLinux) {
      _pendingPlacement=target;
    } else {
      _window.bounds=target.toNative();
      if (fixed) _window.center();
    }
  }
  Rect _startupBounds(Rect initial,bool fixed) {
    if (fixed) {
      final dimensions=DesktopSizing.initial(store);
      final desired=Rect.fromLTWH(initial.left,initial.top,
          dimensions.width.toDouble(),dimensions.height.toDouble());
      // GTK's asynchronous resize leaves center() looking at the old size.
      return _reachable(desired,small:false,centered:Platform.isLinux);
    }
    final rect=Rect.fromLTWH(_number('desktop.x',initial.left),_number('desktop.y',initial.top),
      _number('desktop.width',_number('window_width',1280)),
      _number('desktop.height',_number('window_height',720)));
    final reachable=_reachable(rect,small:false);
    if (store.preference('desktop.x') is num && store.preference('desktop.y') is num &&
        (rect.topLeft-reachable.topLeft).distance>1) {
      _relocated='上次的窗口位置超出当前工作区，已将窗口移回屏幕。';
    }
    return reachable;
  }
  void _remember() {
    if (secondary || _awaitingHome || _transition || _inSystem) return;
    try {
      if (!_window.isVisible || _window.isMinimized || _window.isFullScreen) return;
      final rect=_window.bounds.toRect();
      if (rect.isEmpty || !rect.isFinite) return;
      if (miniature) {
        if (store.preference('rememberPipPosition')==false || _resetSmallBounds==rect) return;
        _resetSmallBounds=null;
        final display=_display(rect,desktopMonitors());
        final bounds=<String,Object?>{
          'windows_pip_x':rect.left,'windows_pip_y':rect.top,
          'windows_pip_width':rect.width,'windows_pip_height':rect.height,
          'windows_pip_display_id':display?.id,
        };
        final storage=store;
        if (storage is PreferenceBatch) {
          (storage as PreferenceBatch).setPreferences(bounds);
        } else {
          bounds.forEach(storage.setPreference);
        }
      } else if (store.preference('rememberWindowGeometry')!=false) {
        final maximized=_window.isMaximized;
        savePreferenceGroup(store,{
          'desktop.max':maximized,
          if (!maximized)...{
            'desktop.x':rect.left,'desktop.y':rect.top,
            'desktop.width':rect.width,'desktop.height':rect.height,
          },
        });
      }
    } catch (_) { /* Geometry is optional; don't break shutdown. */ }
  }

  bool _isVisible({bool fallback=true}) {
    try { return _window.isVisible; } catch (_) { return fallback; }
  }
  bool _isMinimized() {
    try { return _window.isMinimized; } catch (_) { return false; }
  }
  bool _isMaximized() {
    try { return _window.isMaximized; } catch (_) { return false; }
  }

  @override
  void show() {
    if (_closing || _released) return;
    _hideEpoch++;
    _macHidePending=false;
    _clearMinimize();
    // Showing a native window may synchronously emit focus and restore
    // notifications. Snapshot the geometry intent before either call.
    final restoreMaximized=_hiddenMaximized && !miniature && !_inSystem;
    final returning=Platform.isWindows && (_presentationHidden || !_isVisible() || _isMinimized());
    try { if (_window.isMinimized) _window.restore(); } catch (_) {}
    try { _window.show(); } catch (_) {}
    // A monitor can disappear while this HWND is hidden. SW_SHOW and
    // focus leave its old coordinates intact. Preserve intentional spans
    // between displays and the system's own full-screen/maximized bounds.
    if (returning && !_transition && !_inSystem && !_switchingSystem) {
      try {
        if (_window.isVisible && !_window.isMinimized && !_window.isMaximized && !_window.isFullScreen) {
          final box=_window.bounds.toRect();
          if (box.isFinite && !box.isEmpty) {
            final visible=_reachable(box,small:miniature,offscreenOnly:true);
            if (visible!=box) _window.bounds=visible.toNative();
          }
        }
      } catch (_) { /* Monitor enumeration must not prevent a tray restore. */ }
    }
    if (restoreMaximized) {
      try { if (!_window.isMaximized) _window.maximize(); } catch (_) {}
    }
    try { _window.focus(); } catch (_) {}
    if (!_isVisible(fallback:false) || _isMinimized()) {
      _hiddenMaximized=restoreMaximized;
      return;
    }
    _hiddenMaximized=false;
    _visibility(false);
  }

  Future<void> _windowTail=Future.value();
  int _videoOwner=0;
  bool _switchingSystem=false;
  bool _retired()=>_closing || _released;
  Future<T> _queueWindow<T>(Future<T> Function() action) {
    final task=_windowTail.then<T>((_)=>action());
    _windowTail=task.then<void>((_) {},onError:(Object _) {});
    return task;
  }

  void _reportFullscreen(bool value) {
    if (_retired() || _inSystem==value) return;
    _inSystem=value;
    modeChanged?.call(value?WindowMode.fullscreen:miniature?WindowMode.floating:WindowMode.normal);
  }

  Future<void> _applySystem({required bool restore}) {
    final owner=_videoOwner;
    return _queueWindow<void>(() async {
      if (_retired() || owner!=_videoOwner) return;
      if (Platform.isWindows) {
        // Win32 may synchronously dispatch a resize. Do not re-enter a
        // build/layout callback or mutate another engine's window.
        final frames=SchedulerBinding.instance;
        if (frames.schedulerPhase!=SchedulerPhase.idle) {
          await frames.endOfFrame.timeout(const Duration(milliseconds:500),onTimeout:() {});
        }
        await Future<void>.delayed(Duration.zero);
      }
      if (_retired() || owner!=_videoOwner) return;
      if (miniature) _leaveMiniature();
      _transition=true;
      _switchingSystem=true;
      _settle?.cancel();
      try {
        final current=_window.isFullScreen;
        if (restore && !current) { _reportFullscreen(false); return; }
        if (!current) _maxBeforeVideo=_window.isMaximized;
        final target=!current;
        _window.isFullScreen=target;
        // AppKit changes the style mask before finishing its animation.
        // Hold later requests for the notification, with a bounded fallback.
        await waitForDesktopWindow(()=>_window.isFullScreen==target &&
            (!Platform.isMacOS || _inSystem==target),retired:_retired);
        if (_retired()) return;
        final actual=_window.isFullScreen;
        _reportFullscreen(actual);
        if (actual!=target) throw const Failure(Problem.unavailable,'未能切换系统全屏');
        if (!actual && _maxBeforeVideo && !_window.isMaximized) {
          _window.maximize();
        }
      } finally {
        _switchingSystem=false;
        _transition=false;
      }
    });
  }

  @override
  Future<void> toggleSystem()=>_applySystem(restore:false);

  @override
  void pin(bool yes) {
    store.setPreference('windowsPipAlwaysOnTop',yes);
    if (miniature) _window.isAlwaysOnTop=yes;
  }

  @override
  Future<DesktopSize?> resizeWindow(DesktopSize requested) async {
    if (!DesktopSizing.accepts(requested)) throw const FormatException('窗口尺寸超出范围');
    if (_closing || _released || secondary) return null;
    final owner=_videoOwner;
    return _queueWindow<DesktopSize?>(()=>_resize(requested,owner));
  }

  Future<DesktopSize?> _resize(DesktopSize requested,int owner) async {
    if (owner!=_videoOwner) return null;
    if (_closing || _released || _transition || miniature || _inSystem || _window.isFullScreen) return null;
    _transition=true;
    _settle?.cancel();
    try {
      if (_window.isMinimized) {
        _window.restore();
        if (!await waitForDesktopWindow(()=>!_window.isMinimized,retired:_retired) ||
            owner!=_videoOwner) return null;
      }
      if (_window.isMaximized) _window.unmaximize();
      // Let asynchronous window managers commit the restored bounds first.
      await Future<void>.delayed(Duration.zero);
      if (!await waitForDesktopWindow(()=>!_window.isMaximized,retired:_retired) ||
          owner!=_videoOwner || _window.isFullScreen || miniature) return null;
      final before=_window.bounds.toRect();
      final monitor=_display(before,desktopMonitors());
      final desired=Rect.fromCenter(center:before.center,
        width:requested.width.toDouble(),height:requested.height.toDouble());
      final target=_reachable(desired,small:false,preferred:monitor?.id);
      _window.bounds=target.toNative();
      if (before.size!=target.size) {
        await waitForDesktopWindow(()=>_window.bounds.toRect().size!=before.size,
            retired:_retired,timeout:const Duration(milliseconds:500));
      }
      if (_retired() || owner!=_videoOwner || _window.isFullScreen || miniature) return null;
      final applied=_window.bounds.toRect();
      if (!applied.isFinite || applied.isEmpty) return null;
      return (width:applied.width.round(),height:applied.height.round());
    } finally {
      _transition=false;
    }
  }

  @override
  void resizeMiniature(String size) {
    if (!const {'small','medium','large'}.contains(size)) return;
    _resetSmallBounds=null;
    final width=DesktopSizing.miniWidth(size);
    final saved=store.preference('rememberPipPosition')!=false &&
        _number('windows_pip_width',0)>0 && _number('windows_pip_height',0)>0;
    // Explicit size selection supersedes the remembered size, not its origin.
    savePreferenceGroup(store,{
      'floatWindowSize':size,
      if (saved)...{'windows_pip_width':width,'windows_pip_height':width*9/16},
    });
    if (!miniature || _closing || _released) return;
    final old=_window.bounds.toRect();
    _window.bounds=_reachable(Rect.fromLTWH(old.left,old.top,width,width*9/16),
        small:true,preferred:_display(old,desktopMonitors())?.id).toNative();
  }

  @override
  void resetMiniature() {
    final current=miniature?_window.bounds.toRect():null;
    if (miniature) _settle?.cancel();
    savePreferenceGroup(store,{for (final key in const [
      'windows_pip_x','windows_pip_y','windows_pip_width','windows_pip_height','windows_pip_display_id',
    ]) key:null});
    _resetSmallBounds=current;
  }

  @override
  Future<bool> enterMiniature() {
    final owner=_videoOwner;
    return _queueWindow<bool>(()=>_enterMiniature(owner));
  }

  Future<bool> _enterMiniature(int owner) async {
    if (_retired() || owner!=_videoOwner || _transition || _inSystem || _window.isFullScreen) return false;
    if (miniature) return true;
    _remember();
    _settle?.cancel();
    _maxBeforeVideo=_window.isMaximized;
    _transition=true;
    try {
      if (_maxBeforeVideo) {
        _window.unmaximize();
        await Future<void>.delayed(Duration.zero);
        if (!await waitForDesktopWindow(()=>!_window.isMaximized,retired:_retired) ||
            owner!=_videoOwner || _window.isFullScreen) return false;
      }
      final original=_beforeVideo=_window.bounds.toRect();
      miniature=true;
      final saved=store.preference('rememberPipPosition')!=false &&
          _number('windows_pip_width',0)>0 && _number('windows_pip_height',0)>0;
      final width=DesktopSizing.miniWidth(store.preference('floatWindowSize') as String?);
      final height=width*9/16;
      final rect=Rect.fromLTWH(saved?_number('windows_pip_x',original.left):original.right-width-16,
          saved?_number('windows_pip_y',original.top):original.bottom-height-16,
          saved?_number('windows_pip_width',width):width,
          saved?_number('windows_pip_height',height):height);
      _window.minimumSize=const Size(240,135).toNative();
      final monitor=saved?store.preference('windows_pip_display_id'):null;
      _window.bounds=_reachable(rect,small:true,preferred:monitor is String?monitor:null).toNative();
      _window.isAlwaysOnTop=store.preference('windowsPipAlwaysOnTop')==true;
      modeChanged?.call(WindowMode.floating);
      return true;
    } catch (_) {
      if (miniature) _leaveMiniature();
      return false;
    } finally {
      _transition=false;
      if (!miniature && !_retired() && _maxBeforeVideo) {
        try { if (!_window.isFullScreen && !_window.isMaximized) _window.maximize(); } catch (_) {}
      }
    }
  }

  @override
  void restoreVideo() {
    _videoOwner++;
    if (_retired()) return;
    if (_inSystem || _switchingSystem) {
      _applySystem(restore:true).ignore();
    } else if (miniature) {
      _leaveMiniature();
    }
  }

  void _leaveMiniature() {
    if (miniature) {
      _remember();
      miniature=false;
      _resetSmallBounds=null;
      final before=_beforeVideo;
      _beforeVideo=null;
      // A compositor may reject pinning while still accepting the saved
      // size and position. Restore the independent properties separately.
      try { _window.isAlwaysOnTop=_mainPinned; } catch (_) {}
      try { _window.minimumSize=const Size(440,320).toNative(); } catch (_) {}
      if (before!=null) {
        try { _window.bounds=_reachable(before,small:false).toNative(); } catch (_) {}
      }
      if (_maxBeforeVideo) { try { _window.maximize(); } catch (_) {} }
      modeChanged?.call(WindowMode.normal);
    }
  }

  Future<void> _waitForMacHide() async {
    // AppKit can order the window out *after* didExitFullScreen. A tray
    // restore during that animation cancels this request.
    final attempt=++_hideEpoch;
    bool retired()=>_retired() || !_macHidePending || attempt!=_hideEpoch;
    final hidden=await waitForDesktopWindow(()=>!_isVisible() || _isMinimized(),
        retired:retired,timeout:const Duration(milliseconds:1800));
    if (retired()) return;
    _macHidePending=false;
    if (hidden) _didMinimize();
  }

  // The tray's Hide command normally needs no dialog. A mirror movie
  // ends on hide, so it must use the same confirmation as the close button.
  Future<void> requestHide() async {
    if (_asking || _retired() || secondary) return;
    if (recorder.mirrorWriter!=null) {
      await _ask(false);
      return;
    }
    _hideToTray();
  }

  void _hideToTray({void Function(CloseChoice)? applied}) {
    if (_closing || _released || secondary || _macHidePending) return;
    _hideEpoch++;
    _clearMinimize();
    if (applied!=null) {
      // Some compositors finish minimizing after the original request.
      // Never save a failed request on a later unrelated minimize event.
      _pendingMinimize=applied;
      _minimizeDeadline=Timer(const Duration(seconds:2),() {
        if (!_closing && !_released && (!_isVisible() || _isMinimized())) {
          _didMinimize();
        } else {
          final failed=!_closing && !_released && !_macHidePending &&
              _isVisible(fallback:false) && !_isMinimized();
          final notify=_pendingMinimize;
          _clearMinimize();
          if (failed) notify?.call(CloseChoice.cancel);
        }
      });
    }
    _remember();
    _settle?.cancel();
    // A native handle can survive the shell losing its notification entry.
    // Keep the taskbar route back to the app until a real entry is confirmed.
    var hidden=false;
    if (traySupported && _tray!.ensureVisible()) {
      // A repeated hide from the tray must not forget the previous state.
      final wasMax=_hiddenMaximized || !miniature && !_inSystem && _isMaximized();
      try {
        // AppKit exits full screen first. nativeapi then orders the
        // window out on didExitFullScreen, unless show() cancels it.
        _macHidePending=Platform.isMacOS && _window.isFullScreen;
        _window.hide();
        hidden=!_isVisible();
        if (_macHidePending && !hidden) { unawaited(_waitForMacHide()); return; }
        _macHidePending=false;
        if (hidden) _hiddenMaximized=wasMax;
      } catch (_) {
        _macHidePending=false;
        hidden=false;
      }
    }
    if (!hidden) {
      try { _window.minimize(); } catch (_) {}
      if (Platform.isWindows) _taskbarCreated();
    }
    // Minimize can be asynchronous on desktop compositors. If the window
    // stayed visible, the native event will notify us once it actually moves.
    if (hidden || _isMinimized()) _didMinimize();
  }

  @override
  Future<void> requestClose()=>_ask(false);

  @override
  Future<void> requestExit()=>_ask(true);

  // macOS Quit (including the Dock) and other cancelable application
  // exits do not necessarily close the window first. The platform already
  // owns this exit request, so answer it without requesting another exit.
  Future<AppExitResponse> _exitRequested()=>_exitRequest??=
      _answerExit().whenComplete(() { _exitRequest=null; });

  Future<AppExitResponse> _answerExit() async {
    if (_released) return AppExitResponse.exit;
    if (_asking || _closing || !secondary && confirm==null) return AppExitResponse.cancel;
    try {
      await _ask(true,answeringExit:true);
    } catch (_) {
      if (!_released && !_closing) show();
    }
    return _released?AppExitResponse.exit:AppExitResponse.cancel;
  }

  // Reopen the chooser after a failed automatic action. Do not apply
  // this to a manual cancellation or overwrite a newer preferences edit.
  void Function(CloseChoice)? _automaticChoice(bool explicit) {
    if (explicit || secondary || store.preference('dontAskExit')!=true) return null;
    final saved=store.preference('exitChoose');
    if (recorder.mirrorWriter!=null || saved!='minimize' && recorder.recordingOrConverting) return null;
    return (result) {
      if (result!=CloseChoice.cancel) return;
      try {
        replacePreferenceGroup(store,{'dontAskExit':true,'exitChoose':saved},{'dontAskExit':false});
      } catch (_) { /* Keep the window available for a manual retry. */ }
    };
  }

  Future<void> _ask(bool explicit,{bool answeringExit=false}) async {
    if (_asking || _closing || _released) return;
    _asking=true;
    _clearMinimize();
    try {
      if (miniature && !explicit) { restoreVideo(); return; }
      final handler=confirm;
      if (handler==null && !secondary && recorder.recordingOrConverting) {
        show();
        return;
      }
      CloseChoice decision;
      // A scheduled recording can begin while the close dialog is open.
      // A prior decision cannot silently stop an additional active writer.
      while (true) {
        _acceptedChoice=null;
        final automatic=_automaticChoice(explicit);
        final running=recorder.tasks.where((t)=>t.running).map((t)=>t.captureAttempt).toSet();
        final mirror=recorder.mirrorWriter;
        decision=handler!=null?await handler(explicit):CloseChoice.exit;
        if (_closing || _released) return;
        _acceptedChoice??=automatic;
        if (decision==CloseChoice.cancel || secondary) break;
        final newMirror=recorder.mirrorWriter!=null && !identical(recorder.mirrorWriter,mirror);
        // Minimizing also ends an incoming mirror. Confirm a writer which
        // began after the choice, even if hiding was the saved default.
        if (decision==CloseChoice.minimize && !newMirror) break;
        final changed=newMirror ||
            recorder.tasks.any((t)=>t.running && !running.contains(t.captureAttempt));
        if (!changed && recorder.converting.isEmpty) break;
        if (handler==null) { show();return; }
      }
      switch (decision) {
        case CloseChoice.cancel:return;
        case CloseChoice.minimize:
          _hideToTray(applied:_acceptedChoice);
          return;
        case CloseChoice.exit:
          await _finish(answeringExit:answeringExit,applied:_acceptedChoice);
      }
    } finally {
      _acceptedChoice=null;
      _asking=false;
      await _resumeCloseRequests();
    }
  }

  Future<void> _resumeCloseRequests() async {
    if (!Platform.isWindows || _closing || _released) return;
    try { await _channel.invokeMethod<void>('resume'); } catch (_) {}
  }

  /// Called only after the user confirmed installation and the OS accepted
  /// the launch. Do not use the regular close-to-tray preference here.
  Future<bool> installerLaunched() async {
    if (_released) return true;
    if (_asking || _closing || recorder.recordingOrConverting) return false;
    try {
      await _finish();
      return _released;
    } finally {
      // An installer may also have sent WM_CLOSE during the flush. That
      // request was ignored by _ask, but the runner is waiting for a reply.
      await _resumeCloseRequests();
    }
  }

  void _resumeAfterFailedExit([void Function()? recover]) {
    // A storage error during rollback must not strand a hidden window.
    try { recover?.call(); } catch (_) {}
    try { recorder.cancelExit(); } catch (_) {}
    _closing=false;
    if (Platform.isWindows && !_released && _subscription==null) {
      try { _subscription=_manager.addListener(_event); } catch (_) {}
    }
    try { _restoreTray(); } catch (_) { /* The window remains the primary entry. */ }
    show();
  }

  Future<void> _finish({bool system=false,bool answeringExit=false,
      void Function(CloseChoice)? applied}) async {
    if (_closing || _released) return;
    _closing=true;
    _videoOwner++;
    _clearMinimize();
    _rebuildTray?.cancel();
    _rebuildTray=null;
    _settle?.cancel();
    _remember();
    try {
      await recorder.prepareExit().timeout(Duration(seconds:system?3:10));
      if (recorder.converting.isNotEmpty && !system) {
        _resumeAfterFailedExit();
        applied?.call(CloseChoice.cancel);
        return;
      }
    } catch (_) {
      if (!system) {
        _resumeAfterFailedExit();
        applied?.call(CloseChoice.cancel);
        return;
      }
    }
    void Function()? recover;
    try {
      await _link?.disconnect();
      try {
        recover=WatchSession.finishJournal(store);
      } catch (_) {
        if (!system) rethrow;
      }
      // A detached mpv window can still post callbacks to the Dart isolate.
      // Close it while the engine and the session journal are both alive.
      try {
        await WatchSession.closePlaybackWindows(store);
      } catch (_) {
        if (!system) rethrow;
      }
      _tray?.dispose();
      _tray=null;
      // The native window can disappear before the Future below resolves.
      // Commit after draining writers and the journal, while storage is live.
      applied?.call(CloseChoice.exit);
      if (Platform.isWindows) {
        // A successful DestroyWindow tears down the engine before another
        // Dart turn. Stop native event delivery first. A rejected close
        // returns an error here and restores the listener with the tray.
        final listener=_subscription;
        if (listener!=null) {
          _manager.removeListener(listener);
          _subscription=null;
        }
        await _channel.invokeMethod<void>('finish');
      } else if (!answeringExit) {
        final response=await ServicesBinding.instance.exitApplication(AppExitType.required);
        if (response==AppExitResponse.cancel) throw StateError('关闭操作已取消');
      }
    } catch (_) {
      try { applied?.call(CloseChoice.cancel); } catch (_) {}
      _resumeAfterFailedExit(recover);
      return;
    }
    _release();
  }

  void _release() {
    if (_released) return;
    _released=true;
    _videoOwner++;
    _captions.clear();
    unawaited(_link?.disconnect());
    _clearMinimize();
    _acceptedChoice=null;
    _exitListener?.dispose();
    _exitListener=null;
    _loginItem?.dispose();
    _loginItem=null;
    _rebuildTray?.cancel();
    _settle?.cancel();
    _changes?.cancel();
    _tray?.dispose();
    _tray=null;
    final token=_subscription;
    if (token!=null) {
      if (Platform.isWindows) {
        _manager.removeListener(token);
      } else {
        _window.removeListener(token);
      }
    }
    _subscription=null;
    sessionChanged=null;
    if (Platform.isWindows) _channel.setMethodCallHandler(null);
    _window.dispose();
  }
}

/// The source PNG may be shared by several shell sizes. The actual HICON
/// is rasterized separately at both system metrics by the native tray library.
final class _TrayDisplay {
  const _TrayDisplay(this.width,this.height,this.dark,[this.foreground]);
  final int width,height;
  final bool? dark;
  final int? foreground;
  static const _pixels=[16,20,24,28,32,36,40,44,48,52,56,60,64];
  int get assetEdge {
    final edge=math.max(width,height);
    return _pixels.firstWhere((n)=>n>=edge,orElse:()=>_pixels.last);
  }

  static Future<_TrayDisplay?> read() async {
    try {
      final result=await DesktopShell._channel.invokeMapMethod<String,Object?>('trayMetrics')
          .timeout(const Duration(seconds:2));
      final width=result?['edge'],height=result?['height'],dark=result?['dark'];
      final foreground=result?['foreground'];
      if (width is! int || width<=0) return null;
      // Earlier Windows hosts reported only the horizontal edge.
      return _TrayDisplay(width,height is int && height>0?height:width,dark is bool?dark:null,
          foreground is int?foreground:null);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } on TimeoutException {
      return null;
    }
  }
}

class _Tray with WidgetsBindingObserver {
  _Tray(this.host);
  final DesktopShell host;
  native.TrayIcon? icon;
  native.Image? image;
  native.Menu? menu;
  final items=<native.MenuItem>[];
  final remove=<void Function()>[];
  native.MenuItem? centre,showItem,hideItem,exitItem;
  int latest=-1;
  (String,int,int,bool?,int?)? _currentMark;
  bool _observing = false;

  Timer? _environmentTimer;
  int _revision=0;
  // Read the actual shell after the change notification has settled. Ignore
  // an older reply, including a request from an icon replaced by Explorer.
  void refreshEnvironment({bool immediate=false}) {
    if (!Platform.isWindows || icon==null) return;
    _environmentTimer?.cancel();
    final revision=++_revision;
    _environmentTimer=Timer(immediate?Duration.zero:const Duration(milliseconds:120),() async {
      if (revision!=_revision || icon==null) return;
      final display=await _TrayDisplay.read();
      if (revision!=_revision || icon==null || host._closing || host._released) return;
      if (display!=null) host._trayDisplay=display;
      _setMark(latest>0);
    });
  }

  void _setMark(bool recording) {
    final tray=icon;
    if (tray==null) return;
    final windows=Platform.isWindows;
    final template=!recording;
    final display=host._trayDisplay;
    final dark=(windows?display.dark:null) ??
        (PlatformDispatcher.instance.platformBrightness==Brightness.dark);
    final name=recording?'recording':'template';
    final color=!template && dark?'_dark':'';
    final generic='assets/icons/tray_$name$color.png';
    final preferred=windows?'assets/icons/windows/tray_'+name+color+'_'+display.assetEdge.toString()+'.png':generic;
    // For example 18x18 and 20x20 use the same artwork. Reassigning it
    // makes the native layer rebuild at the new edge, including red badges.
    // Windows tints template images with COLOR_WINDOWTEXT in high contrast.
    // Two colour schemes can share the same brightness and icon dimensions.
    (String,int,int,bool?,int?) mark(String file) =>
        (file,display.width,display.height,windows?dark:null,
          windows && template?display.foreground:null);
    if (mark(preferred)==_currentMark) return;
    var path=preferred;
    var next=ImageAsset.fromAsset(path);
    if (next==null && windows) {
      path=generic;
      next=ImageAsset.fromAsset(path);
    }
    if (next==null) {
      if (image==null) throw StateError('Missing tray icon');
      return;
    }
    try {
      // GTK status notifier hosts use their own panel foreground colour.
      // A recording badge is a colour asset, never a template mask.
      if (tray.isIconTemplate!=template) tray.isIconTemplate=template;
      tray.icon=next;
    } catch (_) {
      next.dispose();
      if (image==null) rethrow;
      return;
    }
    final old=image;
    image=next;
    _currentMark=mark(path);
    old?.dispose();
  }

  @override
  void didChangePlatformBrightness() {
    if (Platform.isWindows) { refreshEnvironment(); }
    else { _setMark(latest>0); }
  }

  @override
  void didChangeAccessibilityFeatures() {
    if (Platform.isWindows) refreshEnvironment();
  }

  void start(int count) {
    final tray = native.TrayIcon.create();
    if (tray == null) throw StateError('Missing tray');
    icon = tray;
    latest = count;
    _setMark(count > 0);
    refreshEnvironment(immediate:true);
    WidgetsBinding.instance.addObserver(this);
    _observing = true;
    if(Platform.isMacOS) tray.iconSize=const native.Size(width:18,height:18);
    final list=native.Menu.create();
    if (list==null) throw StateError('Missing menu');
    menu=list;
    native.MenuItem row(String title,void Function() invoke) {
      final item=native.MenuItem.createWithLabelAndType(title,native.MenuItemType.normal);
      if (item==null) throw StateError('Missing menu entry');
      items.add(item);
      final token=item.addListener((e) {
        if (e is native.MenuItemClickedEvent && !host._closing && !host._released &&
            identical(host._tray,this)) invoke();
      });
      remove.add(()=>item.removeListener(token));
      list.addItem(item);
      return item;
    }
    showItem=row(host._labels.show,host.show);
    centre=row(host._labels.recordings,()=>unawaited(_openRecordings()));
    if (!Platform.isLinux) hideItem=row(host._labels.hide,(){
      unawaited(host.requestHide());
    });
    list.addSeparator();
    exitItem=row(host._labels.exit,()=>unawaited(host.requestExit()));
    _recordingLabel(publish:false);
    tray.setContextMenu(list);
    tray.setContextMenuTrigger(Platform.isMacOS?native.ContextMenuTrigger.clicked:native.ContextMenuTrigger.rightClicked);
    final id=tray.addListener((e){
      if (host._closing || host._released || !identical(host._tray,this)) return;
      if (e is native.TrayIconClickedEvent && !Platform.isMacOS) host.show();
      if (e is native.TrayIconRightClickedEvent && Platform.isMacOS) tray.openContextMenu();
    });
    remove.add(()=>tray.removeListener(id));
    // nativeapi registers Windows icons as hidden, independently of setting
    // their bitmap. Do not expose an entry until its actions are ready.
    if (!ensureVisible()) throw StateError('Desktop tray unavailable');
  }

  Future<void> _openRecordings() async {
    host.show();
    final epoch=host._hideEpoch;
    bool retired()=>host._retired() || host._asking || epoch!=host._hideEpoch ||
        !identical(host._tray,this) || icon==null;
    bool visible()=>!host._isMinimized() && host._isVisible();
    if(await waitForDesktopWindow(visible,retired:retired) && !retired() && visible()) {
      host.records?.call();
    }
  }

  bool ensureVisible() {
    try {
      // On Windows this is a shell operation, unlike a bounds query which
      // can fail merely because the icon is in the overflow area.
      return icon?.setVisible(true)==true;
    } catch (_) {
      return false;
    }
  }

  void recording(int count,{bool force=false}) {
    if (!force && latest==count) return;
    latest=count;
    if (force) _currentMark=null;
    _setMark(count > 0);
    _recordingLabel();
  }

  void refreshLabels() {
    if (icon==null) return;
    // Keep the menu listener handles, active image and recording count.
    try { showItem?.label=host._labels.show; } catch (_) {}
    try { hideItem?.label=host._labels.hide; } catch (_) {}
    try { exitItem?.label=host._labels.exit; } catch (_) {}
    _recordingLabel();
  }

  void _recordingLabel({bool publish=true}) {
    final labels=host._labels;
    final suffix=latest<=0?'':' · '+labels.count.replaceAll('{count}',latest.toString());
    try { icon?.setTooltip('PureLive Astra'+suffix); } catch (_) {}
    try { centre?.label=labels.recordings+suffix; } catch (_) {}
    // Linux menu labels change in GTK, while panel hosts cache a D-Bus
    // layout. Republishing the same menu emits LayoutUpdated and preserves
    // item identities and listeners across count and language changes.
    if (publish && Platform.isLinux && menu!=null) {
      try { icon?.setContextMenu(menu); } catch (_) {}
    }
  }

  void dispose() {
    _environmentTimer?.cancel();
    _revision++;
    if (_observing) WidgetsBinding.instance.removeObserver(this);
    _observing = false;
    // The native shell may have destroyed the entry already. One failed
    // unregistration must not keep the remaining callbacks and bitmaps alive.
    void release(void Function() action) {
      try { action(); } catch (_) {}
    }
    for (final clear in remove) {release(clear);}
    remove.clear();
    final tray=icon;
    icon=null;
    release(()=>tray?.setVisible(false));
    release(()=>tray?.setContextMenu(null));
    release(()=>tray?.dispose());
    release(()=>menu?.dispose());
    for (final item in items) {release(()=>item.dispose());}
    items.clear();
    release(()=>image?.dispose());
    menu=null;
    image=null;
    centre=null;
    showItem=hideItem=exitItem=null;
  }
}
