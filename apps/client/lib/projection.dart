import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:math' as math;

import 'package:astra_application/astra_application.dart' show DecoderStart;
import 'package:astra_contracts/astra_contracts.dart';
import 'package:astra_media/astra_media.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nativeapi/nativeapi.dart' as native;
import 'package:window_manager/window_manager.dart' show RectToNative,RectangleToRect;

const _role = 'PURELIVE_ASTRA_WINDOW';
bool get isProjectionProcess => (Platform.isWindows || Platform.isMacOS || Platform.isLinux)
    && Platform.environment[_role] == 'display';

Future<native.Window?> currentHostWindow() async {
  // A window can still be registering during the first Flutter frame.
  final watch=Stopwatch()..start();
  do {
    if (Platform.isWindows) {
      final hwnd=await const MethodChannel('astra/desktop').invokeMethod<int>('host');
      if (hwnd!=null && hwnd!=0) {
        return native.Window.createWithNativeWindow(ffi.Pointer<ffi.Void>.fromAddress(hwnd));
      }
    } else {
      final window=native.WindowManager.instance.getCurrent();
      if (window!=null) return window;
    }
    await Future<void>.delayed(const Duration(milliseconds:50));
  } while (watch.elapsed < const Duration(seconds:5));
  return null;
}

// Some desktop window managers apply a requested state asynchronously.
// Wait for the particular window's state without requiring Flutter frames.
Future<bool> waitForDesktopWindow(bool Function() applied,{required bool Function() retired,
    Duration timeout=const Duration(seconds:2)}) async {
  final watch=Stopwatch()..start();
  while (!retired()) {
    if (applied()) return true;
    if (watch.elapsed>=timeout) break;
    await Future<void>.delayed(const Duration(milliseconds:25));
  }
  return false;
}

typedef DesktopMonitor = ({String id,String name,Rect work,bool primary});
List<DesktopMonitor> desktopMonitors() {
  final displays = native.DisplayManager.instance.getAll();
  try {
    final result = <DesktopMonitor>[];
    for (final display in displays) {
      final work = display.workArea.toRect();
      if (work.isEmpty || !work.isFinite) continue;
      final label = display.name?.trim() ?? '';
      // Refuse to silently switch targets when monitor IDs are reassigned.
      final id = jsonEncode([display.id,label]);
      result.add((id:id,name:label.isEmpty?'显示器 '+(result.length+1).toString():label,
          work:work,primary:display.isPrimary));
    }
    return result;
  } finally {
    for (final display in displays) { display.dispose(); }
  }
}

const _readyMarker = 'ASTRA-DISPLAY-READY';
const _missing = 'ASTRA-DISPLAY-MISSING';
const _retireFailed = 'ASTRA-DISPLAY-RETIRE-FAILED';

/// Only the parent owns the room session. The companion receives the selected
/// media over inherited process pipes. No listening port, temporary playlist,
/// application database, stream URI in argv, or shared texture registry.
final class ProjectionBridge implements DisplayLink {
  ProjectionBridge(this.window);
  final native.Window window;
  Process? _child;
  int _ticket = 0;
  void Function(String?)? _ended;
  String? _last;
  String? _pending;
  bool _sending = false;

  @override
  List<OutputScreen> screens() {
    final available = desktopMonitors();
    if (available.isEmpty) return [];
    final box = window.bounds.toRect();
    double area(Rect candidate) {
      final overlap = box.intersect(candidate);
      return overlap.isEmpty ? 0 : overlap.width*overlap.height;
    }
    final current = available.reduce((a,b) => area(a.work)>=area(b.work) ? a : b);
    return [
      for(final d in available)
        (id:d.id,current:d.id==current.id,
         label:d.name+' · '+d.work.width.round().toString()+' × '+d.work.height.round().toString()+
             (d.primary?' · 主显示器':'')),
    ];
  }

  @override
  Future<void> connect(String target,void Function(String?) ended) async {
    final ticket = ++_ticket;
    if (_child != null) await _detach();
    if (ticket!=_ticket) throw const Failure(Problem.cancelled,'操作已取消');
    if (!screens().any((d) => d.id == target && !d.current)) {
      throw const Failure(Problem.unavailable,'请重新选择另一台显示器');
    }
    final process = await Process.start(Platform.resolvedExecutable,const [],
        environment:const {_role:'display'});
    if (ticket != _ticket) {
      process.kill();
      throw const Failure(Problem.cancelled,'操作已取消');
    }
    _child = process;
    final ready = Completer<bool>();
    String? reason;
    void finish(String? why) {
      if (!ready.isCompleted) ready.complete(false);
      if (_child != process) return;
      final callback = _ended;
      unawaited(disconnect());
      callback?.call(why);
    }
    unawaited(process.stderr.drain<void>().catchError((Object _) {}));
    process.stdout.transform(const Utf8Decoder(allowMalformed:true))
        .transform(const LineSplitter()).listen((event) {
      if (_child != process) return;
      if (event == _readyMarker && !ready.isCompleted) ready.complete(true);
      if (event == _missing || event == _retireFailed) {
        reason = event==_missing?'目标显示器已断开，请重新选择':'副屏停止响应';
        finish(reason);
      }
    },onError:(Object _) => finish('副屏连接已断开'));
    unawaited(process.exitCode.then<void>((code) =>
        finish(reason ?? (code==0 ? null : '副屏窗口意外退出'))));
    unawaited(process.stdin.done.then<void>((_) {},onError:(Object _) {
      finish('副屏连接已断开');
    }));
    try {
      process.stdin.add(utf8.encode(jsonEncode({'target':target})+'\n'));
      await process.stdin.flush().timeout(const Duration(seconds:3));
      final connected = await ready.future.timeout(const Duration(seconds:12),onTimeout:() => false);
      if (!connected || _child != process) {
        throw Failure(Problem.unavailable,reason ?? '副屏未就绪，请检查显示器连接');
      }
      // The main window may have moved while the display process started.
      if (!screens().any((d)=>d.id==target && !d.current)) {
        throw const Failure(Problem.unavailable,'请重新选择另一台显示器');
      }
      _ended = ended;
    } catch (_) {
      if (_child == process) await disconnect();
      rethrow;
    }
  }

  @override
  void select(Line? line,{required bool paused,required String fit}) {
    final child = _child;
    if (child == null || _ended == null) return;
    final usable = line != null && !line.audioOnly && !line.fragmentsOnly && Station.isMediaUri(line.uri);
    final data = jsonEncode({
      if (usable) ...{
        'uri':line.uri.toString(),
        'headers':{for (final e in line.headers.entries)
          if (const {'user-agent','referer','origin','accept','accept-language'}.contains(e.key.toLowerCase()))
            e.key:e.value},
      },
      'pause':paused,'fit':fit,'crop':fit==BoxFit.cover.name,
    });
    if (data == _last) return;
    _last = data;
    _pending = data.length > 65536 ? '{}' : data;
    if (!_sending) unawaited(_write(child));
  }

  Future<void> _write(Process child) async {
    _sending = true;
    try {
      while (_child == child && _pending != null) {
        final data = _pending!;
        _pending = null;
        child.stdin.add(utf8.encode(data+'\n'));
        await child.stdin.flush().timeout(const Duration(seconds:3));
      }
    } catch (_) {
      if (_child == child) {
        final callback = _ended;
        unawaited(disconnect());
        callback?.call('副屏停止响应');
      }
    } finally {
      if (_child == child) _sending = false;
    }
  }

  @override
  Future<void> disconnect() {
    _ticket++;
    return _detach();
  }

  Future<void> _detach() async {
    final process = _child;
    _child = null;
    _ended = null;
    _sending = false;
    _pending = _last = null;
    if (process == null) return;
    try {
      unawaited(process.stdin.close().then<void>((_) {},onError:(Object _) {}));
      await process.exitCode.timeout(const Duration(seconds:2));
    } catch (_) { process.kill(); }
  }
}

void launchProjection() => runApp(MaterialApp(debugShowCheckedModeBanner:false,
    theme:ThemeData.dark(),home:const _Projection()));

class _Projection extends StatefulWidget {
  const _Projection();
  @override
  State<_Projection> createState()=>_ProjectionState();
}

typedef _ProjectionFrame=({Line? source,bool paused,BoxFit fit});

class _ProjectionState extends State<_Projection> {
  native.Window? _window;
  StreamSubscription<String>? _input;
  Timer? _poll;
  DecoderStart? _awaiting;
  StreamSubscription<Failure>? _failures;
  MpvDecoder? _decoder;
  String? _target;
  Rect? _work;
  String _status = '正在连接主窗口';
  Line? _source,_opening;
  bool _ready = false, _closing = false, _busy = false;
  bool _paused=false;
  bool _failed=false;
  Future<void>? _retiring;
  BoxFit _fit=BoxFit.contain;
  _ProjectionFrame? _next;

  static bool _sameInput(Line? a,Line? b)=>a!=null && b!=null && a.deliveryKey==b.deliveryKey &&
      a.headers.length==b.headers.length && a.headers.entries.every((e)=>b.headers[e.key]==e.value);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _begin());
  }

  Future<void> _begin() async {
    try {
      final window = await currentHostWindow();
      if (_closing) { window?.dispose(); return; }
      if (window == null) { await _quit(); return; }
      _window = window;
      window.title = 'PureLive · 多屏联动';
      _input = stdin.transform(utf8.decoder).transform(const LineSplitter())
          .listen(_receive,onError:(Object _) => _quit(),onDone:_quit,cancelOnError:true);
      _poll = Timer.periodic(const Duration(seconds:2),(_) {
        if (!_ready || _closing) return;
        try {
          final monitor = desktopMonitors().where((d)=>d.id == _target).singleOrNull;
          if (monitor == null) {
            unawaited(_quit(missing:true));
          } else if (monitor.work != _work) {
            // A taskbar or Dock resize can change the work area without
            // moving a fullscreen window. Do not leave and re-enter its Space.
            if (window.isFullScreen && monitor.work.contains(window.bounds.toRect().center)) {
              _work=monitor.work;
            } else {
              unawaited(_place(monitor));
            }
          }
        } catch (_) { unawaited(_quit(missing:true)); }
      });
    } catch (_) { await _quit(); }
  }

  void _receive(String row) {
    if (_closing) return;
    try {
      if (row.length > 65536) throw const FormatException();
      final value = jsonDecode(row) as Map<String,dynamic>;
      if (_target == null) {
        _target = value['target'] as String;
        final screen = desktopMonitors().where((d)=>d.id == _target).singleOrNull;
        if (screen == null) { unawaited(_quit(missing:true)); return; }
        unawaited(_place(screen));
      } else {
        final uri=Uri.tryParse(value['uri'] as String? ?? '');
        final source=uri!=null && Station.isMediaUri(uri)
            ?Line(uri,headers:Map<String,String>.from(value['headers'] as Map)):null;
        final fit=BoxFit.values.asNameMap()[value['fit']]??
            (value['crop']==true?BoxFit.cover:BoxFit.contain);
        _next=(source:source,paused:value['pause']==true,fit:fit);
        // Fit and pause changes while waiting for a first frame belong to
        // the current decoder. Only a new input may cancel that start.
        if (!_sameInput(_opening,source)) _awaiting?.cancel();
        if (_ready && !_busy) unawaited(_drain());
      }
    } catch (_) { unawaited(_quit()); }
  }

  Future<void> _place(DesktopMonitor screen) async {
    _ready = false;
    try {
      final window = _window!;
      if (window.isFullScreen) {
        window.isFullScreen = false;
        if (!await waitForDesktopWindow(()=>!window.isFullScreen,retired:()=>_closing)) {
          await _quit();
          return;
        }
      }
      if (_closing) return;
      final rect = screen.work;
      window.bounds = Rect.fromCenter(center:rect.center,width:math.min(rect.width*.8,960.0),
          height:math.min(rect.height*.8,540.0)).toNative();
      if (!await waitForDesktopWindow(()=>rect.contains(window.bounds.toRect().center),
          retired:()=>_closing) || _closing) { await _quit(); return; }
      window.isFullScreen = true;
      if (!await waitForDesktopWindow(()=>window.isFullScreen,retired:()=>_closing) || _closing) {
        await _quit();
        return;
      }
      // A display may have vanished or been reassigned during the native
      // transition. Verify the target before accepting any media.
      final current=desktopMonitors().where((d)=>d.id==screen.id).singleOrNull;
      if (current==null || !current.work.contains(window.bounds.toRect().center)) {
        await _quit(missing:true);
        return;
      }
      if (_work == null) {
        setState(() => _status = '请选择有画面的直播间');
        stdout.writeln(_readyMarker);
        await stdout.flush();
      }
      if (_closing) return;
      _work = current.work;
      _ready = true;
      if (_next != null && !_busy) unawaited(_drain());
    } catch (_) { await _quit(missing:true); }
  }

  // Quit and source replacement may overlap the same surface retirement.
  // Neither may start a second native disposal, or exit ahead of the first.
  Future<void> _release({bool switching=false}) {
    final pending=_retiring;
    if (pending!=null) return pending;
    // Only hand off a fully started, healthy surface to the next stream.
    // Cancelled opens, empty slots, disconnects and failures still close it.
    final reuse=Platform.isWindows && switching && _source!=null && !_failed;
    return _retiring=_detachPlayer(reuse).whenComplete(() { _retiring=null; });
  }

  Future<void> _detachPlayer(bool reuse) async {
    _failed=false;
    final old = _decoder;
    _decoder = null;
    _source = null;
    _opening = null;
    _awaiting?.cancel();
    _awaiting = null;
    _failures?.cancel().ignore();
    _failures = null;
    if (old == null) return;
    // Detach the widget before asking the native surface to retire.
    if (!_closing && mounted) {
      setState(() {});
      await WidgetsBinding.instance.endOfFrame.timeout(const Duration(milliseconds:400),onTimeout:() {});
    }
    try {
      final retire=reuse && !_closing ? old.retireForReuse() : old.close();
      await retire.timeout(Duration(seconds:_closing?2:6));
    } catch (_) {
      // Schedule shutdown after the retirement Future unwinds. Waiting for
      // _quit here would wait on this same Future. Do not restart while a
      // failed surface may still own native textures.
      if (!_closing) unawaited(_quit(failed:true));
    }
  }

  Future<void> _drain() async {
    _busy = true;
    try {
      while (!_closing && (_failed || _ready && _next!=null)) {
        if (_failed) {
          await _release();
          continue;
        }
        final data = _next!;
        _next = null;
        final source=data.source,paused=data.paused;
        if (source==null) {
          if (Platform.isWindows) MpvDecoder.discardStandby();
          await _release();
          if (!_closing) setState(() => _status='请选择有画面的直播间');
          continue;
        }
        _fit=data.fit;
        if (_sameInput(_source,source) && _decoder != null) {
          if (_paused != paused) await _decoder!.pause(paused).timeout(const Duration(seconds:3));
          _paused = paused;
          if (!_closing) setState(() {});
          continue;
        }
        _status = '正在切换画面';
        await _release(switching:true);
        if (_closing || _next != null) continue;
        final player = _decoder = MpvDecoder(silentDisplay:true);
        // Listening for failures below creates the native player.
        if (Platform.isWindows) player.allowReuse();
        _opening=source;
        final start = _awaiting = DecoderStart();
        _failures = player.failures.listen((error) {
          if (_closing || _decoder != player || _failed) return;
          _failed=true;
          start.cancel(error);
          _source=null;
          setState(() => _status='副屏播放中断，请在主窗口切换线路');
          if (!_busy) unawaited(_drain());
        });
        setState(() {});
        final ready = await start.run(player,source,
            deadline:const Duration(seconds:22),audio:() => player.volume(0));
        _awaiting = null;
        _opening=null;
        if (_closing) break;
        if (!ready || _failed) continue;
        _source = source;
        _paused=false;
        if (_next!=null) {
          if (_sameInput(source,_next!.source)) _status='';
          continue;
        }
        if (paused) await player.pause(true).timeout(const Duration(seconds:3));
        _paused = paused;
        if (!_closing && _source==source) setState(() => _status='');
      }
    } catch (_) {
      if (!_closing) {
        try { await _release(); } catch (_) { await _quit(); }
        if (!_closing) setState(() => _status='副屏暂时没有画面，请切换线路');
      }
    } finally {
      _busy = false;
      if (!_closing && (_failed || _ready && _next!=null)) unawaited(_drain());
    }
  }

  Future<void> _quit({bool missing=false,bool failed=false}) async {
    if (_closing) return;
    _closing = true;
    // Invalidate a pending handoff before waiting on the retiring decoder.
    if (Platform.isWindows) MpvDecoder.discardStandby();
    _poll?.cancel();
    _awaiting?.cancel();
    _next = null;
    unawaited(_input?.cancel());
    if (missing || failed) {
      try {
        stdout.writeln(missing?_missing:_retireFailed);
        await stdout.flush().timeout(const Duration(milliseconds:500));
      } catch (_) {}
    }
    try { await _release(); } catch (_) {}
    exit(0);
  }

  @override
  void dispose() {
    unawaited(_quit());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor:Colors.black,
    body:Focus(autofocus:true,onKeyEvent:(_,event) {
      if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape) {
        unawaited(_quit());
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },child:GestureDetector(onDoubleTap:() => _quit(),behavior:HitTestBehavior.opaque,
      child:Stack(fit:StackFit.expand,children:[
        if (_decoder case final decoder?)
          IgnorePointer(child:decoder.display(fit:_fit)),
        if (_status.isNotEmpty) Center(child:Text(_status)),
      ]),
    )),
  );
}
