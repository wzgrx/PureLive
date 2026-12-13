import 'dart:async';
import 'projection.dart';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/services.dart';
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
  @override
  bool get systemFull=>_inSystem;
  @override
  bool miniature=false;

  @override
  List<String> get soundDrivers => [
    'auto',
    if(Platform.isLinux) ...['pulse','pipewire','alsa','jack'],
    if(Platform.isWindows) ...['wasapi','openal'],
    if(Platform.isMacOS) 'coreaudio',
    'null',
  ];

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
        final maximize = store.preference('rememberWindowGeometry') != false &&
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
    if (!_nativeLayout && store.preference('rememberWindowGeometry')!=false && store.preference('desktop.max')==true) {
      try { _window.maximize(); } catch (_) {}
    }
    try {
      _tray=_Tray(this);
      _tray!.start();
      _updateCount();
      _changes=recorder.changes.listen((_)=>_updateCount());
    } catch (_) {
      _tray?.dispose();
      _tray=null;
    }
  }
  void _updateCount() {
    _tray?.recording(recorder.tasks.where((r)=>r.running).length);
  }
  void _event(native.WindowEvent event) {
    if (_closing || event.windowId!=_window.id) return;
    if (event is native.WindowMinimizedEvent) modeChanged?.call(WindowMode.minimized);
    if (event is native.WindowRestoredEvent || (event is native.WindowFocusedEvent && !_window.isMinimized)) {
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

  static Rect _reachable(Rect box,{required bool small}) {
    final displays=native.DisplayManager.instance.getAll();
    try {
      Rect? active,fallback;
      var overlap=0.0;
      for (final screen in displays) {
        final region=screen.workArea.toRect();
        if (region.isEmpty || !region.isFinite) continue;
        if (fallback==null || screen.isPrimary) fallback=region;
        final common=region.intersect(box);
        if (!common.isEmpty && common.width*common.height>overlap) {
          overlap=common.width*common.height;
          active=region;
        }
      }
      final area=active??fallback;
      if (area==null) return box;
      final w=math.min(area.width,math.max(small?240.0:440.0,box.width));
      final h=math.min(area.height,math.max(small?135.0:320.0,box.height));
      final left=active==null?area.center.dx-w/2:box.left;
      final top=active==null?area.center.dy-h/2:box.top;
      return Rect.fromLTWH(left.clamp(area.left,math.max(area.left,area.right-w)).toDouble(),
          top.clamp(area.top,math.max(area.top,area.bottom-h)).toDouble(),w,h);
    } finally {
      for(final screen in displays) {screen.dispose();}
    }
  }

  double _number(String name,double fallback) {
    final value=store.preference(name);
    return value is num && value.isFinite && value.abs()<100000 ? value.toDouble():fallback;
  }
  void _restoreBounds() {
    _window.minimumSize=const Size(440,320).toNative();
    if (store.preference('rememberWindowGeometry')==false) {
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
    if (_awaitingHome || _transition || _inSystem) return;
    try {
      if (_window.isMinimized || _window.isFullScreen) return;
      final rect=_window.bounds.toRect();
      if (rect.isEmpty || !rect.isFinite) return;
      if (miniature) {
        if (store.preference('rememberPipPosition')==false) return;
        store.setPreference('windows_pip_x',rect.left);
        store.setPreference('windows_pip_y',rect.top);
        store.setPreference('windows_pip_width',rect.width);
        store.setPreference('windows_pip_height',rect.height);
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

  @override
  Future<void> toggleSystem() async {
    if (_transition || _closing) return;
    if (miniature) restoreVideo();
    _transition=true;
    try {
      if (_inSystem || _window.isFullScreen) {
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
  }

  @override
  void pin(bool yes) {
    store.setPreference('windowsPipAlwaysOnTop',yes);
    if (miniature) _window.isAlwaysOnTop=yes;
  }

  @override
  Future<bool> enterMiniature() async {
    if (_closing || _transition || _inSystem || _window.isFullScreen) return false;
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
      _window.bounds=_reachable(rect,small:true).toNative();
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
    } else if (_inSystem) {
      unawaited(toggleSystem());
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
    try {
      await _link?.disconnect();
      if (Platform.isWindows) {
        await _channel.invokeMethod<void>('finish');
      } else {
        await ServicesBinding.instance.exitApplication(AppExitType.required);
      }
    } catch (_) {
      recorder.cancelExit();
      _closing=false;
      show();
      return;
    }
    _release();
  }

  void _release() {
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
