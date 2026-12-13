import 'dart:async';
import 'dart:math' as math;
import 'dart:isolate';
import 'package:crypto/crypto.dart' show sha256;
import 'package:connectivity_plus/connectivity_plus.dart';
import 'dart:ffi' as ffi;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:astra_adapters/releases.dart';
import 'package:astra_adapters/routes.dart';
import 'package:astra_adapters/report_share.dart';
import 'dart:typed_data';
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as web;

import 'device_playback.dart';
import 'desktop_shell.dart';
import 'windows_directory.dart';
import 'projection.dart';
import 'public_red_pages.dart';

import 'guide.dart';
import 'device_cipher.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show LicenseRegistry,LicenseEntryWithLineBreaks;
import 'package:mobile_scanner/mobile_scanner.dart' show MobileScanner;
import 'package:qr/qr.dart' show QrImage, QrCode, QrPayload, QrErrorCorrectLevel;
import 'package:astra_adapters/local_exchange.dart';
import 'package:astra_adapters/renderer.dart';
import 'package:astra_adapters/media_remote.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:path_provider/path_provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:astra_presentation/astra_presentation.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:astra_application/astra_application.dart';
import 'package:astra_media/astra_media.dart';
import 'package:astra_media/android_decoder.dart';
import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_adapters/recordings.dart';
import 'package:astra_adapters/playlist_relay.dart';
import 'package:astra_adapters/covers.dart';
import 'package:astra_providers/astra_providers.dart';

part 'channel_management.dart';
part 'update_host.dart';
part 'appearance_host.dart';
part 'background_store.dart';
part 'local_inbox.dart';
part 'live_alerts.dart';
part 'android_recording.dart';
part 'cloud.dart';
part 'account_pages.dart';
part 'official_login.dart';
part 'search_web.dart';
part 'device_exchange.dart';
part 'handset.dart';
part 'screen_movie.dart';
part 'mirror_session.dart';
part 'mirror_views.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const ['直播间表情与平台标志'],await rootBundle.loadString('assets/chat/NOTICE.txt'));
    yield LicenseEntryWithLineBreaks(const ['Remix icons'],await rootBundle.loadString('assets/icons/remix-LICENSE.txt'));
  });
  try {
    if (Platform.isAndroid) {
      AndroidDecoder.initialize();
    } else {
      MpvDecoder.initialize();
    }
    if (isProjectionProcess) {
      launchProjection();
      return;
    }
    final root = Directory(
      (await getApplicationSupportDirectory()).path + '/astra-v1',
    );
    await root.create(recursive: true);
    final store = RoomStore.open(root.path + '/rooms.db');
    store.recordEvent(SystemEvent.start);
    final splash = store.preference('showSplashPage')!=false &&
        !ui.PlatformDispatcher.instance.accessibilityFeatures.disableAnimations;
    if (splash && !Platform.isWindows) runApp(const PureLaunch());
    final transport = WebTransport(settings:store,
        directoryRetry:Platform.isWindows ? windowsDirectory : null);
    final host = Host(root,store,transport);
    final playlists = LocalHls(settings:store);
    final sources = SourceRegistry(
      transport, WebSockets(settings:store), playlists, HttpDate.parse,
      visitors: PublicRedPages(),
      chatIndex:(file)=>rootBundle.loadString(file,cache:false),
      twitchLanguages:()=>selectedBroadcastLanguages(store),
      audioCache:MusicFiles(store,getApplicationCacheDirectory),
      losslessMusic:()=>store.preference('musicLossless')==true,
      bilibiliPreferRaw:()=>store.preference('bilibiliPreferRaw')==true,
      youtubeAllChat:()=>store.preference('youtubeShowAllChat')==true,
      forSite:host.accounts.forSite,
      language:()=>ClientLanguage.resolve(store.preference('language'),
          ui.PlatformDispatcher.instance.locales).requestTag,
      unzip: (data) => WebTransport.unpack(data, limit: 4194304),
      channelHeaders:() => Station.cleanHeaders({'User-Agent':store.preference('customIptvUserAgent')}),
      channels:()=>host.guide.popularChannels,
    );
    final catalog = Catalog(
      sources.all,
      livePlaylist:playlists.live,
      connection:() async {
        if (!Platform.isIOS && !Platform.isAndroid) return DataPath.other;
        final routes=await Connectivity().checkConnectivity();
        if (routes.contains(ConnectivityResult.wifi) || routes.contains(ConnectivityResult.ethernet)) {
          return DataPath.other;
        }
        if (routes.contains(ConnectivityResult.mobile)) return DataPath.mobile;
        return routes.length==1 && routes.first==ConnectivityResult.none ? DataPath.offline:DataPath.other;
      },
      expand: (text) async {
        for (final link in shareLinks(text).where(isShortRoomLink).take(3)) {
          final destination = await transport.expandedRoomLink(link);
          if (destination != null) return destination;
        }
        return null;
      },
    );
    host.agenda = WatchAgenda(store,catalog);
    bool tv = false;
    if (Platform.isAndroid) {
      try {
        tv =
            await const MethodChannel('astra/host')
                .invokeMethod<bool>('television') ??
            false;
      } on PlatformException {
        tv = false;
      }
    }
    final chats = sources.chat;
    final archive = DiskArchive(
      Directory(root.path + '/recordings'),settings:store,
      pick:Platform.isWindows || Platform.isLinux || Platform.isMacOS?() async {
        final parent=await FilePicker.pickDirectory(dialogTitle:'选择录制文件夹的上级目录');
        return parent==null || parent.scheme!='file'?null:Directory.fromUri(parent);
      }:null,
      packager: Platform.isAndroid || Platform.isIOS
          ? (input, output) => MethodChannel(Platform.isIOS?'astra/recording':'astra/host')
                .invokeMethod<void>('convert', {
                  'input': input.path,
                  'output': output.path,
                })
          : null,
    );
    final alerts=Platform.isAndroid ? _AndroidAlerts(store) : null;
    final secondary=DesktopShell.playbackWindow;
    final recorder = Recorder(catalog,store,archive,chats,owner:!secondary);
    recorder.observed=(r)=>alerts?.observed(r,quiet:false);
    final notification=Platform.isAndroid?_AndroidRecording(recorder):null;
    host.recorder=recorder;
    if (alerts!=null && recorder.owner) {
      host.movie=_ScreenMovie(store,() async { await alerts.permission(request:true); });
    }
    if (!secondary) recorder.restore();
    final shares = StreamController<String>();
    if (Platform.isAndroid) {
      const incoming = MethodChannel('astra/intake');
      incoming.setMethodCallHandler((call) async {
        if (call.method == 'share' && call.arguments is String)
          shares.add(call.arguments as String);
      });
      try {
        final initial = await incoming.invokeMethod<String>('ready');
        if (initial != null) shares.add(initial);
      } on PlatformException {
        /* Normal startup still works if sharing is unavailable. */
      }
    }
    // Windows must size the HWND before even the splash frame is submitted.
    final desktop=await DesktopShell.attach(store,recorder);
    if (splash && Platform.isWindows) runApp(const PureLaunch());
    final fonts=_FontShelf(host);
    await fonts.restore();
    final services = Services(
      operatingSystem:Platform.operatingSystem,
      visitVideos:(site) async {
        final page = publicVideoPage(site,'');
        if (page == null) return false;
        return launchUrl(page,mode:LaunchMode.externalApplication);
      },
      visitRoom:(id) async {
        final page = id.publicPage;
        if (page == null) return false;
        return launchUrl(page,mode:LaunchMode.externalApplication);
      },
      wallLimit:await _wallCapacity(),
      desktop:desktop,
      saveFrame:(bytes) async {
        final name='PureLive-'+DateTime.now().millisecondsSinceEpoch.toString()+'.png';
        if (Platform.isAndroid && tv) {
          try {
            return await const MethodChannel('astra/host').invokeMethod<bool>('saveFrame',bytes)??false;
          } on PlatformException {
            // Older TVs can have an external document picker.
          }
        }
        return await FilePicker.saveFile(fileName:name,bytes:bytes)!=null;
      },
      extractLinks:shareLinks,
      qr:(data)=>CustomPaint(painter:_PairImage(data)),
      scanRoom:(Platform.isAndroid || Platform.isIOS || Platform.isMacOS)?
          (context)=>Navigator.of(context).push<String>(MaterialPageRoute<String>(
            builder:(_)=>const _PairScan(room:true))):null,
      webSearch:(context,site,page)=>_searchBrowser(context,catalog,site,page),
      readFollowFile:() async {
        return host.document<String>(4194304,(file,_) async =>
            utf8.decode(await _readSelection(file,4194304)));
      },
      activeFont:fonts.active,
      fonts:fonts,
      accent:_systemAccent,
      releases:_releases(host,recorder,desktop),
      discardStandby:Platform.isAndroid?AndroidDecoder.discardStandby:MpvDecoder.discardStandby,
      agenda: host.agenda,
      backups:host.backups,
      control:host.remoteControls,
      showRemote:host.showRemote,showMirror:(ctx)=>host.showRemote(ctx,mirror:true),
      captureLayer:secondary?null:(child)=>host.mirror.decorate(host.movie?.overlay(child)??child),
      disposeCapture:secondary?null:() {host.mirror.dispose();host.movie?.dispose();},
      accountSites:{for (final site in SignInSite.supported) site.id:site.title},
      manageSite:(context,id) async {
        if (!secondary && host.mirror.occupied) {
          notice(context,'请先结束屏幕共享，再管理登录资料');
          return;
        }
        host.accounts.retry(id);
        await Navigator.push(context,MaterialPageRoute<void>(
          builder:(_)=>_AccountEditor(host,SignInSite.get(id))));
      },
      manageAccounts:(context) async {
        if (!secondary && host.mirror.occupied) {
          notice(context,'请先结束屏幕共享，再管理登录资料');
          return;
        }
        await Navigator.push(context,MaterialPageRoute<void>(builder:(_) => _AccountList(host)));
      },
      receivers:() => RendererSearch((active) async {
        if (Platform.isAndroid) {
          try {
            await const MethodChannel('astra/host').invokeMethod<void>('multicast',active);
          } on PlatformException {
            // Unicast search replies may still be delivered.
          }
        }
      }).events,
      covers: CoverPool(settings:store,directory:getApplicationCacheDirectory),
      checkEndpoint:checkEndpoint,
      saveFollowFile:(text) async {
        final stamp=DateTime.now().millisecondsSinceEpoch;
        final file=await FilePicker.saveFile(fileName:'PureLive-favorites-'+stamp.toString()+'.json',
            bytes:Uint8List.fromList(utf8.encode(text)));
        return file!=null;
      },
      reportQr:(text,{bool favorites=false}) async {
        final report=await LocalReport.open(text,favorites:favorites);
        try {
          return (image:CustomPaint(painter:_PairImage(report.link)),stop:report.close);
        } catch (_) {
          report.close();
          rethrow;
        }
      },
      saveDiagnostic:(text) async {
        final result=await FilePicker.saveFile(fileName:'PureLive-diagnostics.txt',
            bytes:Uint8List.fromList(utf8.encode(text)));
        return result!=null;
      },
      saveInteractions:(String data) async {
        final file = await FilePicker.saveFile(fileName:'PureLive-local-events.json',
          bytes:Uint8List.fromList(utf8.encode(data)));
        return file != null;
      },
      exportJournal:() async {
        final data = Uint8List.fromList(utf8.encode(store.exportObservations()));
        final file = await FilePicker.saveFile(fileName:'PureLive-events.json',bytes:data);
        return file != null;
      },
      incoming: shares.stream,
      window: DevicePlayback(desktop),
      screen:(Platform.isAndroid || Platform.isIOS) && !tv ? MobileScreen():null,
      catalog: catalog,
      chat: chats,
      recorder: recorder,
      recordingVisits:notification?.visits,
      recordingPermission:notification==null || alerts==null?null:() async {
        await alerts.permission(request:true);
        return notification.notifications();
      },
      exportFile: host.exportFile,
      library: store,
      guide: host.guide,
      television: tv,
      player: () => Platform.isAndroid
          ? AndroidDecoder(settings:store,hardware: store.preference('hardware') != false)
          : MpvDecoder(settings:store,hardware: store.preference('hardware') != false),
      diskRewind:!Platform.isAndroid,
      detachedPlayer:Platform.isWindows || Platform.isLinux
          ? () => MpvDecoder(settings:store,hardware:store.preference('hardware')!=false,standalone:true) : null,
      software: () => Platform.isAndroid
          ? AndroidDecoder(settings:store,hardware: false)
          : MpvDecoder(settings:store,hardware: false),
      display: (decoder, fit) => decoder is AndroidDecoder
          ? decoder.display(fit: fit)
          : (decoder as MpvDecoder).display(fit: fit),
      openFile: host.media,
      manageTv: (context) => host.tv(context, tv),
      transfer: host.transfer,
      transferItem:(context,index)=>host.transfer(context,command:index),
      wallpapers: _BackgroundStore(host,tv),
      receiveText:_phoneInput,
      alerts:alerts,
    );
    Room? initial=DesktopShell.openingRoom(catalog);
    if (!secondary && args.isNotEmpty) {
      final file = File(args.first);
      initial = await file.exists()
          ? DirectSource.media(file.absolute.uri)
          : catalog.identify(args.first);
    }
    runApp(PureClient(services,initial:initial,onPresented:(data) {
      if (!data) {
        desktop?.afterFrame();
        if (!secondary) unawaited(host.guide.syncSources().catchError((Object _){ }));
      }
      unawaited(DesktopShell.presentContent(data));
    }));
  } catch (e) {
    runApp(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'PureLive 启动失败（' +
                    e.runtimeType.toString() +
                    '）。请检查磁盘与播放组件。应用未重置本地资料。',
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The limit is a ceiling. The user still explicitly chooses the number
/// of active pictures. No decoder is created by the capacity estimate.
Future<int> _wallCapacity() async {
  if(Platform.isAndroid || Platform.isLinux) {
    try {
      final text=await File('/proc/meminfo').readAsString();
      final total=int.tryParse(RegExp(r'^MemTotal:\s+(\d+)\s+kB',multiLine:true)
          .firstMatch(text)?.group(1)??'');
      if(total!=null && total>0) {
        if(total<=2*1024*1024) return 2;
        if(total<=4*1024*1024) return 4;
      }
    } catch (_) {
      // A host may omit procfs.
    }
  }
  if(Platform.isAndroid || Platform.isIOS) return 4;
  final processors=Platform.numberOfProcessors;
  return processors>=8 ? 9 : processors>=6 ? 6 : 4;
}

/// Use a single handle for the length check and the read. In particular, a
/// changing document must not allocate an unbounded byte array after stat.
Future<Uint8List> _readSelection(File file,int limit) async {
  final reader=await file.open();
  try {
    final length=await reader.length();
    if (length<1 || length>limit) throw const FormatException('文件为空或超出大小限制');
    final bytes=Uint8List(length);
    var offset=0;
    while (offset<length) {
      final n=await reader.readInto(bytes,offset,math.min(offset+262144,length));
      if (n==0) throw const FormatException('文件读取不完整');
      offset+=n;
    }
    if (await reader.readByte()!=-1) throw const FormatException('文件已更改，请重新选择');
    return bytes;
  } finally {
    await reader.close();
  }
}

class Host {
  Host(this.root, this.store, this.net);
  final Directory root;
  final RoomStore store;
  final WebTransport net;
  late final WatchAgenda agenda;
  late final Recorder recorder;
  _ScreenMovie? movie;
  late final mirror=_ScreenLink(this);
  final remoteControls = MediaControls();
  final remoteChanges = ValueNotifier<int>(0);
  late final mediaRemote = MediaRemote(remoteControls,() => remoteChanges.value++);
  Future<void> showRemote(BuildContext context,{bool mirror=false}) async {
    if (!recorder.owner) {
      notice(context,'请在主窗口管理遥控与镜像');
      return;
    }
    remoteControls.stop = mediaRemote.stop;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder:(_) => _HandsetPage(this,mirror:mirror)));
  }
  late final guide = ChannelGuide(store, net);
  late final vault = SealedStore(store,DeviceCipher(root));
  late final accounts = AccountBook(vault,() => store.preference('douyuForceRenew') == true,web:net);
  late final dav = DavProfiles(store,vault);
  late final backups = DavBackups(dav);
  bool get _localFolders=>Platform.isWindows || Platform.isLinux || Platform.isMacOS;
  Future<String?> _lastDirectory(String? key) async {
    if (!_localFolders || key==null) return null;
    final saved=store.preference(key);
    if (saved is! String || saved.trim().isEmpty || saved==key || saved.length>4096 ||
        saved.contains('\u0000') || saved.contains('://')) return null;
    final dir=Directory(saved);
    if (!dir.isAbsolute) return null;
    try { if (await dir.exists().timeout(const Duration(seconds:2))) return dir.path; }
    catch (_) {}
    return null;
  }

  Future<T?> document<T>(int limit,Future<T> Function(File file,String name) use,
      {FileType type=FileType.any,String? rememberDirectory}) async {
    final choice=(await FilePicker.pickFiles(type:type,
        initialDirectory:await _lastDirectory(rememberDirectory))).firstOrNull;
    if (choice==null) return null;
    final path=choice.path;
    if (path!=null && path.isNotEmpty) {
      final file=File(path);
      final value=await use(file,choice.name);
      if (_localFolders && rememberDirectory!=null && file.isAbsolute) {
        try {store.setPreference(rememberDirectory,file.parent.path);} catch (_) {}
      }
      return value;
    }
    if (!Platform.isAndroid || choice.uri.scheme!='content') {
      throw const FormatException('所选文档暂时不可读');
    }
    final staged=await const MethodChannel('astra/host').invokeMethod<String>(
      'stageDocument',{'uri':choice.uri.toString(),'limit':limit});
    if (staged==null) throw const FormatException('文档读取失败');
    final file=File(staged);
    if (!RegExp(r'^astra-pick-[-0-9]+\.tmp$').hasMatch(file.uri.pathSegments.last) ||
        !await FileSystemEntity.identical(file.parent.path,(await getTemporaryDirectory()).path)) {
      throw const FormatException('文档目录无效');
    }
    try {return await use(file,choice.name);}
    finally {try {await file.delete();} on FileSystemException {}}
  }

  Future<File?> pick([FileType type = FileType.any]) async {
    final choices = await FilePicker.pickFiles(type: type);
    final path = choices.firstOrNull?.path;
    return path == null ? null : File(path);
  }

  Future<String?> exportFile(Uri path) async {
    final from = File.fromUri(path);
    final name = from.uri.pathSegments.last;
    if (Platform.isAndroid) {
      final action = await const MethodChannel('astra/host')
          .invokeMethod<Object>('export', {'input': from.path});
      return action == 'downloads'
          ? '已导出至 Download/PureLive'
          : action == true
          ? '已导出录制'
          : null;
    }
    final directory = await FilePicker.pickDirectory(dialogTitle: '选择导出目录');
    if (directory == null) return null;
    final dest = File(
      Directory.fromUri(directory).path + Platform.pathSeparator + name,
    );
    if (await dest.exists())
      throw const Failure(Problem.unavailable, '文件已存在，请选择其他目录');
    await dest.create(exclusive: true);
    try {
      await from.openRead().pipe(dest.openWrite());
      return '已导出录制';
    } catch (_) {
      if (await dest.exists()) await dest.delete();
      rethrow;
    }
  }

  Future<Room?> media() async {
    final file = await pick(FileType.video);
    return file == null ? null : DirectSource.media(file.absolute.uri);
  }

  Future<void> addChannels(
    BuildContext ctx,
    StateSetter refresh,
    bool network,{String? pasted,String? filename}
  ) async {
    try {
      String raw, label;
      Uri? base;
      if (pasted != null) {
        label = '粘贴的播放列表';
        raw = pasted;
      } else if (filename!=null) {
        final file=File(filename);
        if (!file.isAbsolute || !RegExp(r'\.(m3u8?|txt)$',caseSensitive:false).hasMatch(filename) ||
            !await file.exists()) throw const FormatException('请填写可读取的 M3U、M3U8 或 TXT 文件完整路径');
        raw=await guide.decodePlaylist(await _readSelection(file,16*1024*1024));
        label=file.uri.pathSegments.last;
        if (_localFolders) store.setPreference('m3uDirectory',file.parent.path);
      } else if (network) {
        final input = await ask(ctx, '添加播放列表', 'https://…/channels.m3u');
        if (input == null || input.isEmpty) return;
        base = Uri.parse(input);
        label = base.host;
        raw=await guide.playlistText(base);
      } else {
        const limit=16*1024*1024;
        final input=await document<(String,String)>(limit,(file,name) async =>
            (name,await guide.decodePlaylist(await _readSelection(file,limit))),
            rememberDirectory:'m3uDirectory');
        if (input==null) return;
        label=input.$1;
        raw=input.$2;
      }
      if (!ctx.mounted) return;
      final name = await ask(ctx, '播放列表名称', '如「家庭电视」', initial: label);
      if (name == null || name.isEmpty || !ctx.mounted) return;
      final id = PlaylistSource.identifier(name);
      if (name.length>120 || name.contains(RegExp(r'[\r\n\x00]'))) {
        throw const FormatException('播放列表名称需在 120 字内');
      }
      final channels=await parsePlaylist(raw,id,base);
      if (!ctx.mounted) return;
      if (store.playlists.containsKey(id)) {
        final ok = await confirm(
          ctx,
          '替换同名的播放列表？',
          '新列表包含 ' + channels.length.toString() + ' 个频道。',
        );
        if (!ok || !ctx.mounted) return;
      }
      guide.invalidate(id);
      store.savePlaylist(id, name, channels, subscription: base);
      store.setPreference('sync.'+id,false);
      refresh(() {});
    } catch (e) {
      if (ctx.mounted)
        await showDialog<void>(
          context: ctx,
          builder: (c) => AlertDialog(
            title: const Text('未导入播放列表'),
            content: Text(
              e is FormatException ? e.message : '请检查播放列表地址、文件编码或网络。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const AstraText('关闭'),
              ),
            ],
          ),
        );
    }
  }

  Future<void> tv(BuildContext context, bool deviceTv) async {
    final wide =
        store.useTelevision(deviceTv);
    var loading = true;
    final initial = guide.ensureChannels();
    bool started = false;
    final panel = StatefulBuilder(
      builder: (ctx, refresh) {
        if (!started) {
          started = true;
          initial.whenComplete(() {
            if (ctx.mounted) refresh(() => loading = false);
          });
        }
        final summary = loading
            ? '读取中'
            : store.playlists.length.toString() +
                  ' 个列表 · ' +
                  guide.channels.length.toString() +
                  ' 个频道 · ' +
                  guide.count.toString() +
                  ' 个节目';
        Future<void> run(Future<void> Function() job) async {
          if (loading) return;
          refresh(() {
            loading=true;
            guide.error=null;
            guide.syncReport=null;
          });
          try {
            await job();
          } catch (_) {
            if (ctx.mounted) notice(ctx, '导入失败，原有内容已保留');
          } finally {
            if (ctx.mounted) refresh(() => loading = false);
          }
        }

        final toggles=<String,({String label,bool active,VoidCallback flip})>{
          'all':(label:'允许自动同步',active:guide.master,flip:()=>guide.setMaster(!guide.master)),
          if(guide.canSync) 'playlist.'+guide.current:(label:'自动同步当前播放列表',
              active:guide.auto,flip:guide.toggleSync),
          'shared':(label:'自动同步默认节目单',active:guide.guideEnabled('shared'),
              flip:()=>guide.toggleGuide('shared')),
          for(final entry in store.importedGuides.entries)
            if(store.guideFeed(entry.key)!=null) 'source.'+entry.key:(
              label:'自动同步节目单 · '+entry.value,active:guide.guideEnabled(entry.key),
              flip:()=>guide.toggleGuide(entry.key)),
        };
        void flip(String key) {
          if(!ctx.mounted || loading || !toggles.containsKey(key)) return;
          try {
            refresh(toggles[key]!.flip);
          } catch (_) {
            notice(ctx,'同步设置保存失败');
          }
        }
        final actions = <String, VoidCallback>{
          store.playlists.containsKey(ChannelGuide.builtin)
              ? '更新内置频道'
              : '恢复内置频道': () =>
              run(() => guide.reload(channels: true)),
          '粘贴播放列表':() => _importText(ctx,refresh),
          if (!Platform.isIOS) '输入文件路径':()=>run(() async {
            final value=await ask(ctx,'输入文件路径','本机可读取的 M3U、M3U8 或 TXT 文件');
            if (value==null || value.isEmpty || !ctx.mounted) return;
            await addChannels(ctx,refresh,false,filename:value);
          }),
          if (guide.current.isNotEmpty) '管理频道':() => _stations(ctx,refresh),
          if (store.playlists.isNotEmpty)
            '热门页显示 · '+(store.playlists[guide.popular]??'默认'):()=>_popularScope(ctx,refresh),
          if (store.importedGuides.isNotEmpty) ...{
            '默认节目源 · '+(store.importedGuides[store.defaultGuide]??'自动'):()=>_defaultSource(ctx,refresh),
            '当前列表的节目源':() => _guideSources(ctx,refresh),
          },
          '同步间隔 · ' + guide.syncHours.toString() + ' 小时':() => _interval(ctx,refresh),
          'IPTV 用户代理':() => _agent(ctx,refresh),
          if (guide.canSync && guide.current != ChannelGuide.builtin)
            '同步当前播放列表': () => run(() => guide.sync(guide.current)),
          '同步全部网络来源':()=>run(()=>guide.syncSources(manual:true)),
          '更新默认节目单': () => run(guide.reloadDefault),
          '添加节目源':() => run(() async {
            final raw = await ask(ctx,'添加节目源','XMLTV 的 HTTP 或 HTTPS 链接');
            if (!ctx.mounted || raw == null || raw.isEmpty) return;
            final uri = Uri.parse(raw);
            if (!['https','http'].contains(uri.scheme) || uri.userInfo.isNotEmpty || uri.host.isEmpty) {
              notice(ctx,'节目源需使用 HTTP 或 HTTPS 链接');
              return;
            }
            final label = await ask(ctx,'节目源名称','输入名称',initial:uri.host);
            if (!ctx.mounted || label == null || label.isEmpty) return;
            await guide.addGuide(uri,label);
          }),
          if (guide.current.isNotEmpty)
            '导入 XMLTV 文件': () => run(() async {
              final scope = guide.current;
              const limit=48*1024*1024;
              final data=await document<Uint8List>(limit,(file,_)=>_readSelection(file,limit));
              if (data!=null) await guide.loadGuide(data,scope:scope);
            }),
        };
        if (wide)
          return TelevisionLists(
            items: store.playlists,
            actions: actions,
            toggles:{for(final pair in toggles.entries) pair.key:(
              label:pair.value.label,active:pair.value.active,flip:()=>flip(pair.key))},
            busy:loading,
            summary: !loading ? (guide.error??guide.syncReport??summary) : summary,
            current: store.preference('playlist') as String?,
            onImport: (network) => addChannels(ctx, refresh, network),
            onSelect: (key) {
              guide.select(key);
              Navigator.pop(ctx);
            },
            onDelete: (key) async {
              if (await confirm(ctx, '移除播放列表？', store.playlists[key] ?? '') &&
                  ctx.mounted) {
                guide.remove(key);
                refresh(() {});
              }
            },
          );
        return ListView(
          shrinkWrap: true,
          children: [
            ListTile(title: const AstraText('网络电视'), subtitle: Text(summary)),
            if (loading) const LinearProgressIndicator(),
            if (!loading && guide.error != null)
              ListTile(title: Text(guide.error!)),
            if (!loading && guide.syncReport!=null)
              ListTile(title:Text(guide.syncReport!)),
            for(final pair in toggles.entries)
              SwitchListTile(key:ValueKey(pair.key),title:Text(pair.value.label),
                subtitle:pair.key=='all'?const Text('启动时检查已开启的网络来源，本地文件不参与'):null,
                value:pair.value.active,onChanged:loading?null:(_)=>flip(pair.key)),
            for (final e in actions.entries)
              ListTile(title: Text(e.key), onTap: loading ? null : e.value),

            for (final row in store.playlists.entries)
              ListTile(
                title: Text(row.value),
                selected: store.preference('playlist') == row.key,
                leading:Icon(store.preference('playlist') == row.key ? Icons.check : Icons.playlist_play),
                onTap: () {
                  guide.select(row.key);
                  Navigator.pop(ctx);
                },
                trailing: IconButton(
                  tooltip: '移除',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    if (await confirm(ctx, '移除播放列表？', row.value) &&
                        ctx.mounted) {
                      guide.remove(row.key);
                      refresh(() {});
                    }
                  },
                ),
              ),
            ListTile(
              leading: const Icon(Icons.link),
              title: const Text('从链接导入'),
              onTap: () => addChannels(ctx, refresh, true),
            ),
            ListTile(
              leading: const Icon(Icons.file_open),
              title: const Text('从文件导入'),
              onTap: () => addChannels(ctx, refresh, false),
            ),
          ],
        );
      },
    );
    await Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>wide?panel:
      Scaffold(appBar:AppBar(title:const AstraText('IPTV 直播源')),body:SafeArea(
        child:Align(alignment:Alignment.topCenter,child:ConstrainedBox(
          constraints:const BoxConstraints(maxWidth:760),child:panel))))));
  }

  Future<bool> confirm(BuildContext ctx, String title, String content) async =>
      await showDialog<bool>(
        context: ctx,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(content),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const AstraText('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const AstraText('确认'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _saveBackup(BuildContext ctx,int action) async {
    final follows=action==2;
    final compressed=action==4;
    try {
      String? folder=await _lastDirectory('backupDirectory');
      if (!ctx.mounted) return;
      var settings=store.preference('backupContents')!='data';
      if (!follows) {
        var choosing=false;
        final choice=await showModalBottomSheet<bool>(
          context:ctx,useSafeArea:true,showDragHandle:true,isScrollControlled:true,
          constraints:const BoxConstraints(maxWidth:580),
          builder:(sheet)=>StatefulBuilder(builder:(context,refresh)=>SingleChildScrollView(
            padding:const EdgeInsets.fromLTRB(18,0,18,20),
            child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Text('新备份包含哪些内容？',style:Theme.of(context).textTheme.titleLarge),
              const SizedBox(height:8),
              const Text('不包含登录信息、直链、直播源和录制文件。'),
              const SizedBox(height:12),
              for (final mode in [false,true])
                ListTile(
                  contentPadding:const EdgeInsets.symmetric(horizontal:12),
                  shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(14)),
                  selected:settings==mode,
                  selectedTileColor:Theme.of(context).colorScheme.secondaryContainer,
                  title:Text(mode?'应用数据与设置':'仅应用数据'),
                  subtitle:Text(mode?'包含可迁移的偏好，保留各设备本地路径':'关注、历史、标签、备注、屏蔽列表和观看计划等'),
                  trailing:settings==mode?const Icon(Icons.check):null,
                  onTap:choosing?null:()=>refresh(()=>settings=mode)),
              if (_localFolders) ListTile(
                contentPadding:EdgeInsets.zero,
                leading:const Icon(Icons.folder_open_outlined),
                title:const AstraText('备份目录'),
                subtitle:Text(folder??'保存时选择',maxLines:2,overflow:TextOverflow.ellipsis),
                trailing:folder==null?null:IconButton(tooltip:'忘记目录',icon:const Icon(Icons.close),
                  onPressed:choosing?null:(){
                    store.setPreference('backupDirectory','');
                    refresh(()=>folder=null);
                  }),
                onTap:choosing?null:() async {
                  refresh(()=>choosing=true);
                  try {
                    final dir=await FilePicker.pickDirectory(dialogTitle:'选择备份目录',initialDirectory:folder);
                    if (dir!=null && dir.scheme=='file' && sheet.mounted) {
                      folder=Directory.fromUri(dir).path;
                      store.setPreference('backupDirectory',folder);
                    }
                  } catch (_) {
                    if (sheet.mounted) notice(sheet,'目录不可用，保存时可重新选择');
                  } finally {
                    if (context.mounted) refresh(()=>choosing=false);
                  }
                }),
              const SizedBox(height:16),
              FilledButton(onPressed:choosing?null:()=>Navigator.pop(sheet,settings),
                child:Text(compressed?'保存压缩备份':'保存 JSON 备份')),
            ]),
          )));
        if (choice==null || !ctx.mounted) return;
        settings=choice;
      }
      const limit=32*1024*1024;
      final raw=utf8.encode(follows?store.exportFavorites():store.exportProfile(includeSettings:settings));
      if (raw.length>limit) {
        notice(ctx,'备份超过 32 MB，请先单独导出关注列表');
        return;
      }
      final bytes=compressed ? await Isolate.run(()=>Uint8List.fromList(gzip.encode(raw))) : raw;
      if (!ctx.mounted) return;
      if (bytes.length>limit) {notice(ctx,'压缩文件超过 32 MB，请选择 JSON 格式');return;}
      final stamp=DateTime.now().toIso8601String().substring(0,19).replaceAll(':','').replaceFirst('T','-');
      final kind=follows?'favorites':settings?'profile':'data';
      final location=await FilePicker.saveFile(initialDirectory:folder,
          fileName:'PureLive-'+kind+'-'+stamp+(compressed?'.json.gz':'.json'),bytes:bytes);
      if (location==null) return;
      try {
        if (!follows) store.setPreference('backupContents',settings?'settings':'data');
        if (_localFolders && location.scheme=='file') {
          store.setPreference('backupDirectory',File.fromUri(location).parent.path);
        }
      } catch (_) {
        if (ctx.mounted) notice(ctx,'已保存备份，未记住本次选择');
        return;
      }
      if (ctx.mounted) notice(ctx,follows?'已导出关注列表':settings?'已备份应用数据与设置':'已备份应用数据');
    } catch (_) {
      if (ctx.mounted) notice(ctx,'备份未保存，请检查目标目录和可用空间');
    }
  }

  Future<void> transfer(BuildContext ctx,{int? command}) async {
    if (!recorder.owner) {notice(ctx,'请在主窗口管理备份和同步');return;}
    final action = command ?? await showModalBottomSheet<int>(
      context: ctx,
      useSafeArea: true,
      showDragHandle: true,
      builder: (s) => ListView(
        shrinkWrap: true,
        children: [
          for (final entry in transferOptions.indexed)
            ListTile(
              title: Text(entry.$2),
              onTap: () => Navigator.pop(s, entry.$1),
            ),
        ],
      ),
    );
    if (action == null || !ctx.mounted) return;
    try {
      if (action == 6) {
        await Navigator.push(ctx,MaterialPageRoute<void>(builder:(_) => _SyncPage(this)));
        return;
      }
      if (action == 5) {
        await Navigator.push(ctx,MaterialPageRoute<void>(builder:(_) => _DavPage(this)));
        return;
      }
      if (action >= 2) {
        await _saveBackup(ctx,action);
        return;
      }
      const limit=32*1024*1024;
      final plan=await document<TransferPlan>(action==1?512*1024*1024:limit,(file,_) async =>
          action==1?store.previewLegacy(file):store.previewBytes(await _readSelection(file,limit)),
          rememberDirectory:'backupDirectory');
      if (plan==null || !ctx.mounted) return;
      await preview(ctx,plan);
    } catch (_) {
      if (ctx.mounted) notice(ctx,'读取未完成，请核对文件内容和版本');
    }
  }

  Future<bool> preview(BuildContext ctx,TransferPlan plan,{bool Function()? valid}) async {
    try {
      final summary =
          '关注 ' +
          plan.favorites.length.toString() +
          '，历史 ' +
          plan.history.length.toString() +
          '，兼容设置 ' +
          plan.settings.length.toString() +
          '，备注 ' +
          plan.notes.length.toString() +
          '，关联组 ' +
          plan.groups.length.toString() +
          '，标签房间 ' +
          plan.tags.length.toString() +
          '。' +
          (plan.untouched.isEmpty
              ? ''
              : '另有 ' + plan.untouched.length.toString() + ' 张表留在原库。');
      var withLocalEvents = false, withInteractions = false, withTv = false;
      final tv = plan.television;
      final previous = plan.previous;
      var withServers=false,withRecordings=false;
      final sources=recorder.recordSources;
      final importCount=plan.recording.rows.where((item) {
        final room=Room.read(item['room'] as Json);
        return sources.contains(room.id.source) && recorder[room.id]==null;
      }).length;
      var restrict=false;
      final replace = await showDialog<bool>(
        context: ctx,
        builder: (c) => AlertDialog(
          title: const Text('导入预览'),
          scrollable: true,
          content: Column(mainAxisSize:MainAxisSize.min,children:[
            Text(summary + '合并会保留已有资料。替换仅更新平台关注，其他项目继续合并。'),
            if (!plan.automation.empty)
              Text('轮播队列 ' + plan.automation.queue.length.toString() + ' 间，新增观看计划默认暂停，候选 ' +
                plan.automation.plans.length.toString() + ' 项。'),
            if (plan.automation.tagRules > 0)
              const Text('标签开播规则按名称合并，新增规则默认暂停。启用后会跟随本机同名标签下的关注变动。'),
            if (previous != null && previous.protectedCount + previous.unknown > 0)
              Text('原库保留 ' + previous.protectedCount.toString() + ' 条密文和 ' + previous.unknown.toString() +
                  ' 个历史配置项。新应用需重新登录。'),
            if (previous != null && previous.endpoints.isNotEmpty)
              StatefulBuilder(builder:(_,refresh) => CheckboxListTile(
                contentPadding:EdgeInsets.zero,title:Text('导入 ' + previous.endpoints.length.toString() + ' 个 WebDAV 服务器地址'),
                subtitle:const Text('只导入地址和名称，稍后手动填写登录信息'),
                value:withServers,onChanged:(v) => refresh(() => withServers = v == true),
              )),
            if (tv != null && !tv.empty)
              StatefulBuilder(builder:(_,refresh) => CheckboxListTile(
                contentPadding:EdgeInsets.zero,
                title:Text('导入 ' + tv.playlists.toString() + ' 个列表、' + tv.channels.toString() +
                  ' 个频道、' + tv.sources.toString() + ' 个节目源和 ' + tv.programmes.toString() + ' 个节目'),
                subtitle:Text('播放和订阅地址可能含私人参数，仅存本机。默认关闭同步，忽略文件路径和认证请求头。' +
                    (tv.skipped == 0 ? '' : '已跳过 ' + tv.skipped.toString() + ' 条不完整记录。')),
                value:withTv,onChanged:(v) => refresh(() => withTv = v == true),
              )),
            if(importCount>0)
              StatefulBuilder(builder:(_,refresh)=>CheckboxListTile(
                contentPadding:EdgeInsets.zero,
                title:Text('合并 '+importCount.toString()+' 个录制任务'),
                subtitle:const Text('保留画质与弹幕偏好，导入后暂停。旧文件留在原位置。'),
                value:withRecordings,onChanged:(v)=>refresh(()=>withRecordings=v==true))),
            if(plan.recording.skipped>0)
              Text('已跳过 '+plan.recording.skipped.toString()+' 条无效或仅本机可用的录制记录'),
            if (plan.interactions.isNotEmpty)
              StatefulBuilder(builder:(_,refresh) => CheckboxListTile(
                contentPadding:EdgeInsets.zero,
                title:Text('导入 ' + plan.interactions.length.toString() + ' 条本地互动记录'),
                subtitle:const Text('包含本地文字和模拟礼物，仅合并记录，保留最近 2000 条'),
                value:withInteractions,
                onChanged:(v) => refresh(() => withInteractions = v == true),
              )),
            if (plan.observations.isNotEmpty)
              StatefulBuilder(builder:(_,refresh) => CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title:Text('同时导入 ' + plan.observations.length.toString() + ' 条本地观看事件'),
                subtitle:const Text('只保存在本机，不会开启后续记录'),
                value:withLocalEvents,
                onChanged:(v) => refresh(() => withLocalEvents = v == true),
              )),
          ]),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const AstraText('取消'),
            ),
            if (plan.hasFollows && plan.hasOtherData)
              TextButton(
                onPressed:() {
                  restrict=true;
                  Navigator.pop(c);
                },
                child:const Text('仅恢复关注与分区'),
              ),
            if (plan.favorites.isNotEmpty)
              TextButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('替换关注'),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('合并'),
            ),
          ],
        ),
      );
      if (!ctx.mounted || valid?.call()==false) return false;
      if (restrict) return preview(ctx,plan.followsOnly(),valid:valid);
      if (replace==null) return false;
      if (plan.automation.empty && !withRecordings && !withServers && !withTv && !withInteractions && !withLocalEvents && plan.favorites.isEmpty && plan.history.isEmpty &&
          plan.notes.isEmpty && plan.groups.isEmpty && plan.visits.isEmpty && plan.tags.isEmpty && plan.settings.isEmpty) {
        notice(ctx,'未选择要导入的记录');
        return false;
      }
      if (replace &&
          !await confirm(
            ctx,
            '确认替换已有平台关注？',
            '仅保留本次导入的 ' +
                plan.favorites.length.toString() +
                ' 个平台关注。本地视频和网络电视不受影响。',
          ))
        return false;
      if (!ctx.mounted || valid?.call() == false) return false;
      final added = store.merge(plan, replaceFollows:replace,withLocalEvents:withLocalEvents,
        withInteractions:withInteractions,withTv:withTv,withServers:withServers,
        recordSources:withRecordings?sources:const <String>{});
      if(withRecordings && added) recorder.attachImported();
      if (added && plan.automation.plans.isNotEmpty) agenda.reload();
      notice(ctx,added ? '导入完成' : '这份内容已经导入过');
      return true;
    } catch (_) {
      if (ctx.mounted) notice(ctx, '操作未完成，请核对文件内容和版本');
      return false;
    }
  }
}
