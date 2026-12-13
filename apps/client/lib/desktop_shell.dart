import 'dart:async';
import 'projection.dart';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding,SchedulerPhase;
import 'package:astra_application/astra_application.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:nativeapi/nativeapi.dart' as native;
import 'package:tray_manager/tray_manager.dart' show ImageAsset;
import 'package:window_manager/window_manager.dart' show SizeToNative,RectToNative,RectangleToRect;

final class DesktopShell implements DesktopHost {
  DesktopShell._(this._window,this.store,this.recorder);
  final native.Window _window;
  final Library store;
  final Recorder recorder;
  static const _channel=MethodChannel('astra/desktop');
  final _manager=native.WindowManager.instance;
  Timer? _settle;
  bool _closing=false,_asking=false,_maxBeforeVideo=false;
  bool _transition=false,_inSystem=false;
  Rect? _beforeVideo;
  native.ListenerId? _subscription;
  StreamSubscription<void>? _changes;
  _Tray? _tray;
  @override
  Future<CloseChoice> Function(bool exiting)? confirm;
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
      return Room(key,name:key.value,status:key.source=='replay'?Broadcast.replay:Broadcast.unknown);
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
    var path=picked?.firstOrNull?.path;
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
    if (address.userInfo.isNotEmpty || line.lease!=null ||
        !const {'https','http','rtsp','rtmp','rtmps','file'}.contains(address.scheme) ||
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
    DesktopShell? shell;
    try {
      final target=await currentHostWindow();
      if (target==null) return null;
      final live=DesktopShell._(target,store,recorder);
      shell=live;
      live._restoreBounds();
      live._subscription=live._manager.addListener(live._event);
      if (Platform.isWindows) {
        _channel.setMethodCallHandler((call) async {
          if (call.method=='sessionEnd') {
            unawaited(live._finish(system:true));
          } else if (call.method=='setupExit') {
            unawaited(live._ask(true));
          } else if (call.method=='close') {
            unawaited(live._ask(false));
          } else {
            throw MissingPluginException();
          }
        });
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

  static Future<void> presentContent(bool refreshed) async {
    if (!Platform.isWindows) return;
    try {
      await _channel.invokeMethod<void>(refreshed?'firstData':'homeFrame');
    } catch (_) { /* Presentation hints never block the client. */ }
  }

  bool _nativeLayout = false;
  bool _awaitingHome = true;
  void afterFrame() {
    if (_closing || !_awaitingHome) return;
    _awaitingHome = false;
    if (!secondary && !_nativeLayout && store.preference('rememberWindowGeometry')!=false && store.preference('desktop.max')==true) {
      try { _window.maximize(); } catch (_) {}
    }
    if (secondary) return;
    if (!supportsMenuIcon || store.preference('showMenuBarIcon')!=false) _showTray();
    _changes=recorder.changes.listen((_)=>_updateCount());
  }

  bool _showTray() {
    if (_tray!=null) return true;
    try {
      _tray=_Tray(this);
      _tray!.start();
      _updateCount();
      return true;
    } catch (_) {
      _tray?.dispose();
      _tray=null;
      return false;
    }
  }

  @override
  bool setMenuIcon(bool visible) {
    if (!supportsMenuIcon || _closing) return false;
    if (visible && !_showTray()) return false;
    if (!visible) {
      _tray?.dispose();
      _tray=null;
    }
    store.setPreference('showMenuBarIcon',visible);
    return true;
  }
  void _updateCount() {
    _tray?.recording(recorder.tasks.where((r)=>r.running).length);
  }
  void _event(native.WindowEvent event) {
    if (_closing || event.windowId!=_window.id) return;
    if (event is native.WindowMinimizedEvent) modeChanged?.call(WindowMode.minimized);
    if (event is native.WindowRestoredEvent || event is native.WindowMaximizedEvent ||
        (event is native.WindowFocusedEvent && !_window.isMinimized)) {
      modeChanged?.call(WindowMode.restored);
    }
    if (event is native.WindowCloseRequestedEvent) {
      if (Platform.isWindows) return;
      event.request.cancel();
      scheduleMicrotask(()=>_ask(false));
    } else if (event is native.WindowEnteredFullScreenEvent) {
      _inSystem=true;
      modeChanged?.call(WindowMode.fullscreen);
    } else if (event is native.WindowExitedFullScreenEvent) {
      _inSystem=false;
      modeChanged?.call(WindowMode.normal);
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

  static Rect _reachable(Rect box,{required bool small,String? preferred}) {
    final area=_display(box,desktopMonitors(),preferred:preferred)?.work;
    if (area==null) return box;
    final w=math.min(area.width,math.max(small?240.0:440.0,box.width));
    final h=math.min(area.height,math.max(small?135.0:320.0,box.height));
    final center=!area.overlaps(box);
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
    if (secondary || store.preference('rememberWindowGeometry')==false) {
      final desired=Rect.fromLTWH(_window.bounds.toRect().left,_window.bounds.toRect().top,
          _number('window_width',1280),_number('window_height',720));
      _window.bounds=_reachable(desired,small:false).toNative();
      _window.center();
      return;
    }
    final initial=_window.bounds.toRect();
    final rect=Rect.fromLTWH(_number('desktop.x',initial.left),_number('desktop.y',initial.top),
      _number('desktop.width',_number('window_width',1280)),
      _number('desktop.height',_number('window_height',720)));
    _window.bounds=_reachable(rect,small:false).toNative();
  }
  void _remember() {
    if (secondary || _awaitingHome || _transition || _inSystem) return;
    try {
      if (_window.isMinimized || _window.isFullScreen) return;
      final rect=_window.bounds.toRect();
      if (rect.isEmpty || !rect.isFinite) return;
      if (miniature) {
        if (store.preference('rememberPipPosition')==false) return;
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
        store.setPreference('desktop.max',_window.isMaximized);
        if (_window.isMaximized) return;
        store.setPreference('desktop.x',rect.left);
        store.setPreference('desktop.y',rect.top);
        store.setPreference('desktop.width',rect.width);
        store.setPreference('desktop.height',rect.height);
      }
    } catch (_) { /* Geometry is optional; don't break shutdown. */ }
  }

  @override
  void show() {
    if (_closing) return;
    if (_window.isMinimized) _window.restore();
    _window.show();
    _window.focus();
    modeChanged?.call(WindowMode.restored);
  }

  Future<void> _windowTail=Future.value();
  int _videoOwner=0;
  Future<void> _applySystem({required bool restore}) {
    final owner=_videoOwner;
    final task=_windowTail.then<void>((_) async {
      if (_closing || owner!=_videoOwner) return;
      if (Platform.isWindows) {
        // Win32 may synchronously dispatch a resize. Do not re-enter a
        // build/layout callback or mutate another engine's window.
        final frames=SchedulerBinding.instance;
        if (frames.schedulerPhase!=SchedulerPhase.idle) await frames.endOfFrame;
        await Future<void>.delayed(Duration.zero);
      }
      if (_closing || owner!=_videoOwner) return;
      if (miniature) _leaveMiniature();
      _transition=true;
      try {
        final current=_inSystem || _window.isFullScreen;
        if (restore && !current) return;
        if (current) {
          _window.isFullScreen=false;
          _inSystem=false;
          if (_maxBeforeVideo && !_window.isMaximized) _window.maximize();
          modeChanged?.call(WindowMode.normal);
        } else {
          _maxBeforeVideo=_window.isMaximized;
          _window.isFullScreen=true;
          _inSystem=true;
          modeChanged?.call(WindowMode.fullscreen);
        }
      } finally {
        _transition=false;
      }
    });
    _windowTail=task.then<void>((_) {},onError:(Object _) {});
    return task;
  }

  @override
  Future<void> toggleSystem()=>_applySystem(restore:false);

  @override
  void pin(bool yes) {
    store.setPreference('windowsPipAlwaysOnTop',yes);
    if (miniature) _window.isAlwaysOnTop=yes;
  }

  @override
  Future<bool> enterMiniature() async {
    final owner=_videoOwner;
    await _windowTail;
    if (_closing || owner!=_videoOwner || _transition || _inSystem || _window.isFullScreen) return false;
    if (miniature) return true;
    _remember();
    _maxBeforeVideo=_window.isMaximized;
    if (_maxBeforeVideo) _window.unmaximize();
    final original=_beforeVideo=_window.bounds.toRect();
    try {
      miniature=true;
      final saved=store.preference('rememberPipPosition')!=false &&
          _number('windows_pip_width',0)>0 && _number('windows_pip_height',0)>0;
      final width=switch (store.preference('floatWindowSize')) {
        'small'=>320.0,'large'=>576.0,_=>432.0
      };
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
      restoreVideo();
      return false;
    }
  }

  @override
  void restoreVideo() {
    _videoOwner++;
    if (_closing) return;
    if (miniature) {
      _leaveMiniature();
    } else if (_inSystem) {
      _applySystem(restore:true).ignore();
    }
  }

  void _leaveMiniature() {
    if (miniature) {
      _remember();
      miniature=false;
      _window.isAlwaysOnTop=false;
      _window.minimumSize=const Size(440,320).toNative();
      final before=_beforeVideo;
      _beforeVideo=null;
      if (before!=null) _window.bounds=_reachable(before,small:false).toNative();
      if (_maxBeforeVideo) _window.maximize();
      modeChanged?.call(WindowMode.normal);
    }
  }

  @override
  Future<void> requestExit()=>_ask(true);

  Future<void> _ask(bool explicit) async {
    if (_asking || _closing) return;
    _asking=true;
    try {
      if (miniature && !explicit) { restoreVideo(); return; }
      final handler=confirm;
      final decision=handler!=null?await handler(explicit):CloseChoice.exit;
      if (_closing) return;
      switch (decision) {
        case CloseChoice.cancel:return;
        case CloseChoice.minimize:
          _remember();
          if (_tray!=null && !Platform.isLinux) { _window.hide(); } else { _window.minimize(); }
          modeChanged?.call(WindowMode.minimized);
          return;
        case CloseChoice.exit:
          await _finish();
      }
    } finally {
      _asking=false;
      if (Platform.isWindows && !_closing) await _channel.invokeMethod<void>('resume');
    }
  }

  Future<void> installerLaunched()=>_finish();
  Future<void> _finish({bool system=false}) async {
    if (_closing) return;
    _closing=true;
    _settle?.cancel();
    _remember();
    try {
      await recorder.prepareExit().timeout(Duration(seconds:system?3:10));
      if (recorder.converting.isNotEmpty && !system) {
        recorder.cancelExit();
        _closing=false;
        show();
        return;
      }
    } catch (_) {
      if (!system) {
        recorder.cancelExit();
        _closing=false;
        show();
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
      if (Platform.isWindows) {
        await _channel.invokeMethod<void>('finish');
      } else {
        final response=await ServicesBinding.instance.exitApplication(AppExitType.required);
        if (response==AppExitResponse.cancel) throw StateError('关闭操作已取消');
      }
    } catch (_) {
      recover?.call();
      recorder.cancelExit();
      _closing=false;
      show();
      return;
    }
    _release();
  }

  void _release() {
    _released=true;
    _loginItem?.dispose();
    _loginItem=null;
    _settle?.cancel();
    _changes?.cancel();
    _tray?.dispose();
    _tray=null;
    final token=_subscription;
    if (token!=null) _manager.removeListener(token);
    _subscription=null;
    if (Platform.isWindows) _channel.setMethodCallHandler(null);
    _window.dispose();
  }
}

class _Tray {
  _Tray(this.host);
  final DesktopShell host;
  native.TrayIcon? icon;
  native.Image? image;
  native.Menu? menu;
  final items=<native.MenuItem>[];
  final remove=<void Function()>[];
  native.MenuItem? centre;
  int latest=-1;
  void start() {
    final asset=ImageAsset.fromAsset('macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_64.png');
    if (asset==null) throw StateError('Missing icon');
    image=asset;
    final tray=native.TrayIcon.create();
    if (tray==null) throw StateError('Missing tray');
    icon=tray;
    tray.icon=asset;
    if(Platform.isMacOS) tray.iconSize=const native.Size(width:18,height:18);
    final list=native.Menu.create();
    if (list==null) throw StateError('Missing menu');
    menu=list;
    native.MenuItem row(String title,void Function() invoke) {
      final item=native.MenuItem.createWithLabelAndType(title,native.MenuItemType.normal);
      if (item==null) throw StateError('Missing menu entry');
      items.add(item);
      final token=item.addListener((e) {
        if (e is native.MenuItemClickedEvent) invoke();
      });
      remove.add(()=>item.removeListener(token));
      list.addItem(item);
      return item;
    }
    row('显示 PureLive',host.show);
    centre=row('录制中心',(){
      host.show();
      host.records?.call();
    });
    row('退出 PureLive',()=>unawaited(host.requestExit()));
    tray.setContextMenu(list);
    tray.setContextMenuTrigger(Platform.isMacOS?native.ContextMenuTrigger.clicked:native.ContextMenuTrigger.rightClicked);
    final id=tray.addListener((e){
      if (e is native.TrayIconClickedEvent && !Platform.isMacOS) host.show();
      if (e is native.TrayIconRightClickedEvent && Platform.isMacOS) tray.openContextMenu();
    });
    remove.add(()=>tray.removeListener(id));
  }

  void recording(int count) {
    if (latest==count) return;
    latest=count;
    final suffix=count==0?'':' · $count 路录制中';
    icon?.setTooltip('PureLive Astra'+suffix);
    centre?.label='录制中心'+suffix;
  }

  void dispose() {
    for (final clear in remove) {clear();}
    remove.clear();
    icon?.setContextMenu(null);
    icon?.dispose();
    menu?.dispose();
    for (final item in items) {item.dispose();}
    image?.dispose();
  }
}
