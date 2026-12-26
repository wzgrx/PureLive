import 'dart:async';
import 'dart:math' as math;
import 'dart:isolate';
import 'package:crypto/crypto.dart' show sha256,sha1;
import 'package:connectivity_plus/connectivity_plus.dart';
import 'dart:ffi' as ffi;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:astra_adapters/releases.dart';
import 'package:astra_adapters/routes.dart';
import 'package:astra_adapters/legacy_files.dart';
import 'package:astra_adapters/report_share.dart';
import 'dart:typed_data';
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as web;

import 'client_data.dart';
import 'device_playback.dart';
import 'desktop_shell.dart';
import 'translation_host.dart';
import 'local_discovery.dart';
import 'windows_directory.dart';
import 'site_http.dart';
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
import 'package:astra_media/android_stream.dart';
import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_adapters/recordings.dart';
import 'package:astra_adapters/playlist_relay.dart';
import 'package:astra_adapters/covers.dart';
import 'package:astra_providers/astra_providers.dart';

part 'channel_management.dart';
part 'shared_documents.dart';
part 'source_actions.dart';
part 'update_host.dart';
part 'appearance_host.dart';
part 'font_catalogue.dart';
part 'background_store.dart';
part 'local_inbox.dart';
part 'local_access.dart';
part 'live_alerts.dart';
part 'launch_problem.dart';
part 'android_recording.dart';
part 'cloud.dart';
part 'backup_phrase.dart';
part 'transfer_views.dart';
part 'legacy_directory.dart';
part 'backup_controls.dart';
part 'account_pages.dart';
part 'twitch_access_page.dart';
part 'official_login.dart';
part 'search_web.dart';
part 'device_exchange.dart';
part 'handset.dart';
part 'screen_movie.dart';
part 'mirror_session.dart';
part 'mirror_files.dart';
part 'mirror_views.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (FrameDiagnostics.enabled) FrameDiagnostics.install();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const ['直播间表情与平台标志'],await rootBundle.loadString('assets/chat/NOTICE.txt'));
    if (Platform.isAndroid) {
      yield LicenseEntryWithLineBreaks(const ['media-kit Android stream output','srtdroid-core','SRT','OpenSSL'],
          await rootBundle.loadString('assets/licenses/android-streams.txt'));
    }
    yield LicenseEntryWithLineBreaks(const ['Remix icons'],await rootBundle.loadString('assets/icons/remix-LICENSE.txt'));
  });
  await _startupStep('初始化播放组件',() async {
    if (Platform.isAndroid) {
      AndroidDecoder.initialize();
    } else {
      MpvDecoder.initialize();
    }
    if (isProjectionProcess) {
      launchProjection();
      return;
    }
    await _startupStep('打开本地资料库',() async {
      final data = await ClientData.open(
        windowsBundle: Platform.isWindows ? File(Platform.resolvedExecutable).parent : null,
      );
      final store = RoomStore.open(data.root.path + '/rooms.db');
      await _startClient(args,data,store);
    });
  });
}

Future<void> _startClient(List<String> args,ClientData data,RoomStore store) =>
  _startupStep('准备直播服务',() async {
    final root=data.root;
    if(Platform.isAndroid) {
      unawaited(store.previousAndroidExit((since)=>const MethodChannel('astra/controls')
          .invokeMapMethod<String,Object?>('previousExit',since)));
    }
    try { store.recordEvent(SystemEvent.start); } catch (_) { /* Optional event log. */ }
    final splash = store.preference('showSplashPage')!=false &&
        !ui.PlatformDispatcher.instance.accessibilityFeatures.disableAnimations;
    if (splash && !Platform.isWindows) runApp(const PureLaunch());
    final transport = WebTransport(settings:store,siteRequest:PublicSiteClient.available,
        directoryRetry:Platform.isWindows ? windowsDirectory : null);
    final host = Host(root,store,transport);
    unawaited(host.twitchAccess.resume());
    final memoryMiB=await _physicalMemoryMiB();
    final playlists = LocalHls(settings:store,
      cacheRoot:Platform.isAndroid?getApplicationCacheDirectory:null);
    final sockets=WebSockets(settings:store);
    const plainChat=bool.fromEnvironment('PURE_LIVE_PLAIN_WS_UA');
    final chatSockets=plainChat?WebSockets(settings:store,plainUserAgent:true):sockets;
    final sources = SourceRegistry(
      transport, sockets, playlists, HttpDate.parse,
      chatSockets:chatSockets,
      visitors: PublicRedPages(),
      chatIndex:(file)=>rootBundle.loadString(file,cache:false),
      twitchLanguages:()=>selectedBroadcastLanguages(store),
      twitchAccess:host.twitchAccess,
      liveMeObservations:store.liveMeObservations,
      audioCache:MusicFiles(store,getApplicationCacheDirectory),
      losslessMusic:()=>store.preference('musicLossless')==true,
      bilibiliPreferRaw:()=>store.preference('bilibiliPreferRaw')==true,
      redPresence:()=>store.preference('redChatPresence')==true,
      youtubeAllChat:()=>store.preference('youtubeShowAllChat')==true,
      forSite:host.accounts.forSite,
      refreshDouyuLines:()=>store.preference('douyuForceRenew') == true,
      language:()=>ClientLanguage.resolve(store.preference('language'),
          ui.PlatformDispatcher.instance.locales).requestTag,
      unzip: (data) => WebTransport.unpack(data, limit: 4194304),
      channelHeaders:() => Station.cleanHeaders({'User-Agent':store.preference('customIptvUserAgent')}),
      channels:()=>host.guide.popularChannels,
      currentChannel:store.currentChannel,programmes:host.guide.programmes,
    );
    // Resolve copyable media separately from account-backed playback.
    late final publicSources=SourceRegistry(transport,sockets,playlists,HttpDate.parse,
      chatSockets:chatSockets,
      visitors:PublicRedPages(),channels:()=>const <Room>[],
      unzip:(data)=>WebTransport.unpack(data,limit:4194304));
    DataPath classify(List<ConnectivityResult> routes) {
      if (routes.contains(ConnectivityResult.wifi) || routes.contains(ConnectivityResult.ethernet)) {
        return DataPath.other;
      }
      if (routes.contains(ConnectivityResult.mobile)) return DataPath.mobile;
      return routes.isNotEmpty && routes.every((route)=>route==ConnectivityResult.none)
          ? DataPath.offline : DataPath.other;
    }
    final network=Platform.isIOS || Platform.isAndroid ? Connectivity() : null;
    final paths=network?.onConnectivityChanged.map(classify).distinct();
    final catalog = Catalog(
      sources.all,
      profileRevision:host.accounts.loginRevision,
      profileChanges:host.accounts.loginChanges,
      streamDecoder:Platform.isAndroid
          ?(room,line,software)=>AndroidStreamDecoder.select(room,line,software,store,memoryMiB):null,
      archivePlaylist:playlists.archive,
      // mpv probes every HLS rendition before playback. Media3 selects its
      // own adaptive track and keeps the native audio path.
      livePlaylist:(site,line)=>playlists.live(site,line,rankVariants:!Platform.isAndroid),
      bufferedPlaylist:Platform.isAndroid?playlists.buffered:null,
      dataPaths:paths,
      connectivity:paths?.map((path)=>path!=DataPath.offline).distinct(),
      connection:network==null?null:() async =>classify(await network.checkConnectivity()),
      expandWhile: (text,check) async {
        for (final link in shareLinks(text).where(isShortRoomLink).take(3)) {
          check();
          final destination=KilaLink.parse(link)?.hosted==true
              ? await sources.all.whereType<Kilakila>().single.expandShare(link,check:check)
              : await transport.expandedRoomLink(link);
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
      } on MissingPluginException {
        tv = false;
      } on PlatformException {
        tv = false;
      }
    }
    host.television=tv;
    final chats = sources.chat;
    final archive = DiskArchive(
      // Resolve the system's app-support alias once, not the user-selected
      // recording tree. Normalize Windows separators before child checks.
      Directory.fromUri(Directory(await root.resolveSymbolicLinks()).uri.resolve('recordings')),settings:store,
      findOlder:host._olderFolders,canBrowseOlder:!Platform.isIOS,
      pick:Platform.isAndroid?_androidRecordingFolder:Platform.isWindows || Platform.isLinux || Platform.isMacOS?() async {
        final parent=await FilePicker.pickDirectory(dialogTitle:'选择录制文件夹的上级目录');
        return parent==null || parent.scheme!='file'?null:Directory.fromUri(parent);
      }:null,
      packager: Platform.isAndroid || Platform.isIOS
          ? (input, output) => MethodChannel(Platform.isIOS?'astra/recording':'astra/host')
                .invokeMethod<void>('convert', {
                  'input': input.path,
                  if (Platform.isAndroid) 'library':host._recordingLibrary(input),
                  'output': output.path,
                })
          : null,
    );
    final alerts=Platform.isAndroid ? _AndroidAlerts(store) : null;
    final secondary=DesktopShell.playbackWindow;
    final recorder = Recorder(catalog,store,archive,chats,owner:!secondary);
    if (!secondary) recorder.beginMonitorObservation=host.agenda.beginMonitorObservation;
    recorder.onObservation=(room,requested) {
      alerts?.observed(room,quiet:false,requested:requested);
    };
    final notification=Platform.isAndroid?_AndroidRecording(recorder):null;
    host.recorder=recorder;
    if (alerts!=null && recorder.owner) {
      host.movie=_ScreenMovie(store,() async { await alerts.permission(request:true); });
    }
    // Keep the same session and recorder if loading the window or fonts fails.
    var restored=secondary;
    Future<void> attachWindow() async {
      if (!restored) {
        recorder.restore();
        restored=true;
      }
      final shares = StreamController<String>();
      final documents=StreamController<SharedDocument>();
      final inboxSignals=StreamController<void>.broadcast();
      final shortcutChanges=StreamController<void>.broadcast();
      const incoming=MethodChannel('astra/intake');
      final mobile=(Platform.isAndroid || Platform.isIOS) && !tv && !secondary;
      String? published;
      Map<String,String>? launcherWords;
      int shortcutRequest=0,labelRequest=0;
      String? publishing;
      Future<({String key,Room? room})?> updateLauncher(bool take) async {
        try {
          final key=take?await incoming.invokeMethod<String>('takeShortcut'):null;
          final recent=<String,Room>{};
          final titles=<String,String>{};
          for (final item in store.history) {
            if (item.id.publicPage==null || item.finitePlayback ||
                const {'file','direct','iptv'}.contains(item.id.source)) continue;
            final id='room.'+sha256.convert(utf8.encode(item.id.key)).toString().substring(0,24);
            final label=item.name.replaceAll(RegExp(r'[\x00-\x1f]'),' ').trim();
            if (label.isEmpty || label.contains('://')) continue;
            recent[id]=item;
            titles[id]=label.characters.take(18).toString();
            if (titles.length==2) break;
          }
          final labels=launcherWords;
          final stamp=jsonEncode([labels,titles]);
          if (labels!=null && stamp!=published && stamp!=publishing) {
            final request=++shortcutRequest;
            published=null;
            publishing=stamp;
            try {
              final saved=await incoming.invokeMethod<bool>('setShortcuts',{
                'labels':labels,
                'rooms':[for(final e in titles.entries) {'id':e.key,'title':e.value}],
              });
              if (saved==true && request==shortcutRequest) published=stamp;
            } on PlatformException { /* Still deliver the selected room. */ }
              on MissingPluginException { /* Retry when the host is ready. */ }
            finally {
              if (request==shortcutRequest) publishing=null;
            }
          }
          if (key!=null && key.isNotEmpty) return (key:key,room:recent[key]);
        } on PlatformException { /* Launcher action support is optional. */ }
          on MissingPluginException { /* Hosts without a home-screen menu. */ }
        return null;
      }
      Future<void> localizeSystem(Map<String,String> labels) async {
        final request=++labelRequest;
        // Keep shortcut identity and private history separate from the
        // vocabulary used by Android's background services.
        if (Platform.isAndroid) {
          try {
            await incoming.invokeMethod<void>('setSystemLabels',labels);
          } on PlatformException { /* Keep platform fallbacks. */ }
            on MissingPluginException { /* An older host only knows shortcuts. */ }
        }
        if (!mobile || request!=labelRequest) return;
        launcherWords={
          'search':labels['搜索直播']!,
          'records':labels['录制中心']!,
          'recent':labels['最近观看']!,
        };
        await updateLauncher(false);
      }
      if (mobile || Platform.isAndroid || Platform.isMacOS && !secondary) {
        incoming.setMethodCallHandler((call) async {
          if (call.method=='inboxReady') {
            inboxSignals.add(null);
            return;
          }
          if (tv && call.method=='tvBackPhase') {
            final event=switch (call.arguments) {
              'down'=>SystemEvent.tvBackDown,
              'delegated'=>SystemEvent.tvBackDelegated,
              'up'=>SystemEvent.tvBackUp,
              'ignored'=>SystemEvent.tvBackIgnored,
              'paired'=>SystemEvent.tvBackPaired,
              'system'=>SystemEvent.tvBackSystem,
              _=>null,
            };
            if (event!=null) store.recordEvent(event);
            return;
          }
          if (call.method=='shortcutReady') shortcutChanges.add(null);
          if (call.method == 'share' && call.arguments is String)
            shares.add(call.arguments as String);
        });
      }
      if (mobile || Platform.isAndroid) {
        try {
          try {
            final initial=await incoming.invokeListMethod<String>('readyShares');
            if (initial!=null) {
              for (final item in initial) { shares.add(item); }
            }
          } on MissingPluginException {
            if (Platform.isAndroid) {
              final item=await incoming.invokeMethod<String>('ready');
              if (item!=null) shares.add(item);
            }
          }
        } on MissingPluginException {
          // A host without a share receiver can still start.
        } on PlatformException {
          /* Normal startup still works if sharing is unavailable. */
        }
      }
      // Windows must size the HWND before even the splash frame is submitted.
      final desktop=await DesktopShell.attach(store,recorder);
      final iosPicture=await DevicePlayback.supportsPicture();
      if (splash && Platform.isWindows) runApp(const PureLaunch());
      final fonts=_FontShelf(host);
      Future<void> present() async {
        await fonts.restore();
        final lowMemory=memoryMiB!=null && memoryMiB<=2048;
        final covers=CoverPool(settings:store,directory:getApplicationCacheDirectory,
          parallel:lowMemory?3:6,maxBytes:(lowMemory?4:12)<<20);
        final translationFlavor =
            const String.fromEnvironment('PURELIVE_FLAVOR') == 'ai'
            ? TranslationBuildFlavor.pureLiveAi
            : TranslationBuildFlavor.standard;
        final translationHost = ClientTranslationHost(
          directory: const BonjourDirectory(),
          store: store,
          secrets: SealedTranslationSecretStore(host.vault),
          recorder: recorder,
          dataDirectory: root,
          recordingDirectory: Directory(archive.folderPath),
          resolveRecordingFile: (file) {
            final link = archive.open(file).link;
            return link != null && link.scheme == 'file'
                ? File.fromUri(link)
                : null;
          },
          flavor: translationFlavor,
          exportSubtitleFile: (subtitleFile) async {
            final bytes = await subtitleFile.readAsBytes();
            final name = subtitleFile.uri.pathSegments.isEmpty
                ? 'subtitle.srt'
                : subtitleFile.uri.pathSegments.last;
            return await FilePicker.saveFile(fileName: name, bytes: bytes) != null;
          },
          openSubtitleFolder: (dir) async =>
              launchUrl(dir.uri, mode: LaunchMode.externalApplication),
        );
        final playbackWindow=DevicePlayback(desktop,iosPicture:iosPicture,covers:covers,overlayFace:fonts.overlayFace);
        if (!secondary && desktop!=null) host.mirror.bindDesktop(playbackWindow);
        // A same-identity upgrade keeps the previous database alongside
        // Astra. Offer a preview, but don't open it or migrate on startup.
        final priorAvailable = recorder.owner && !secondary &&
            (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) &&
            await PriorInstallation.find(root.parent) != null;
        final services = Services(
          hasPriorInstallation:priorAvailable,
          operatingSystem:Platform.operatingSystem,
          visitVideos:(site) async {
            final page = publicVideoPage(site,'');
            if (page == null) return false;
            return launchUrl(page,mode:LaunchMode.externalApplication);
          },
          visitTikTokDirectory:(category) async {
            final page=TikTokLiveLink.directory(category);
            if (page==null) return false;
            return launchUrl(page,mode:LaunchMode.externalApplication);
          },
          visitArea:(address) async {
            final page=address.officialPage;
            if (page==null) return false;
            return launchUrl(page,mode:LaunchMode.externalApplication);
          },
          visitRoom:(id) async {
            final page = id.sharePage;
            if (page == null) return false;
            return launchUrl(page,mode:LaunchMode.externalApplication);
          },
          wallLimit:_wallCapacity(memoryMiB),
          desktop:desktop,
          saveFrame:host.savePicture,
          extractLinks:shareLinks,
          mediaForUri:(uri)=>DirectSource.media(uri),handleLink:host.handleLink,
          qr:(data)=>CustomPaint(painter:_PairImage(data)),
          scanCompanion:(Platform.isAndroid || Platform.isIOS || Platform.isMacOS)?
              (context)=>Navigator.of(context).push<String>(_scannerPage(companion:true)):null,
          scanRoom:(Platform.isAndroid || Platform.isIOS || Platform.isMacOS)?
              (context)=>Navigator.of(context).push<String>(_scannerPage(room:true)):null,
          webSearch:(context,site,page)=>_searchBrowser(context,catalog,site,page),
          readFollowFile:() async {
            return host.document<String>(4194304,(file,name) async {
              final ext=name.split('.').last.toLowerCase();
              final type=switch(ext) {
                'jpg'||'jpeg'||'png'||'gif'||'webp'||'bmp'=>'图片',
                'mp4'||'ts'||'mkv'||'flv'||'mov'=>'录像',
                'm3u'||'m3u8'=>'播放列表',
                'zip'||'7z'||'rar'=>'压缩包',
                _=>null,
              };
              if (type!=null) throw Failure(Problem.malformed,
                '所选文件是'+type+'。请重新选择 4 MiB 以内的 UTF-8 文本或关注 JSON 文件。');
              final data=await _readSelection(file,4194304);
              return _decodeFollowSelection(data);
            });
          },
          activeFont:fonts.active,
          fonts:fonts,
          accent:_systemAccent,
          releases:_releases(host,recorder,desktop,portable:data.portable),
          discardStandby:Platform.isAndroid?AndroidDecoder.discardStandby:MpvDecoder.discardStandby,
          agenda: host.agenda,
          backups:host.backups,
          control:host.remoteControls,
          showRemote:host.showRemote,showMirror:(ctx)=>host.showRemote(ctx,mirror:true),
          captureLayer:secondary?null:(child)=>host.mirror.decorate(host.movie?.overlay(child)??child),
          disposeCapture:secondary?null:() {host.twitchAccess.dispose();host.mirror.dispose();host.movie?.dispose();},
          accountSites:{for (final site in SignInSite.supported) site.id:site.title},
          accountPage:(path)=>_accountPage(host,path,secondary:secondary),
          dataPage:(path)=>secondary || !host.recorder.owner?null:switch(path) {
            '/remote_sync'=>_SyncPage(host),
            '/web_dav_page'=>_DavPage(host),
            '/iptv'=>host.channelPage(tv),
            '/playback_remote'=>host.handsetPage(),
            '/screen_mirror'=>host.handsetPage(mirror:true),
            _=>null,
          },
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
          localDevices:_allowLocalDevices,
          receivers:() => RendererSearch((active) async {
            if (Platform.isAndroid) {
              try {
                await const MethodChannel('astra/host').invokeMethod<void>('multicast',active);
              } on PlatformException {
                // Unicast search replies may still be delivered.
              }
            }
          }).events,
          covers:covers,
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
              return (image:ReportCode(report.link,CustomPaint(painter:_PairImage(report.link))),stop:report.close);
            } catch (_) {
              report.close();
              rethrow;
            }
          },
          saveTranslation:(text,{required srt}) async {
            final suffix=srt?'srt':'txt';
            final stamp=DateTime.now().millisecondsSinceEpoch;
            return await FilePicker.saveFile(fileName:'PureLive-subtitles-$stamp.$suffix',
              bytes:Uint8List.fromList(utf8.encode(text)))!=null;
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
          saveJournalReport:(text) async {
            final stamp=DateTime.now().millisecondsSinceEpoch;
            final file=await FilePicker.saveFile(fileName:'purelive-watch-'+stamp.toString()+'.txt',
                bytes:Uint8List.fromList(utf8.encode(text)));
            return file!=null;
          },
          saveJournalText:(text) async {
            final data=Uint8List.fromList(utf8.encode(text));
            return await FilePicker.saveFile(fileName:'PureLive-events.json',bytes:data)!=null;
          },
          exportJournal:() async {
            final data = Uint8List.fromList(utf8.encode(store.exportObservations()));
            final file = await FilePicker.saveFile(fileName:'PureLive-events.json',bytes:data);
            return file != null;
          },
          incoming: shares.stream,incomingFiles:documents.stream,
          inboxSignals:inboxSignals.stream,importDocument:host.importDocument,
          launcherSignals:shortcutChanges.stream,launcher:mobile?updateLauncher:null,
          localizeSystem:(mobile || (Platform.isAndroid && !secondary))?localizeSystem:null,
          window: playbackWindow,
          screen:(Platform.isAndroid || Platform.isIOS) && !tv ? MobileScreen():null,
          catalog: catalog,
          publicSource:(site)=>publicSources.all.firstWhere((source)=>source.id==site),
          chat: chats,
          recorder: recorder,
          recordingVisits:notification?.visits,
          matchRecordingPositions:host._matchRecordingPositions,
          recordingPermission:notification==null || alerts==null?null:() async {
            await alerts.permission(request:true);
            return notification.notifications();
          },
          exportFile: host.exportFile,
          library: store,
          guide: host.guide,
          television: tv,
          player: () => Platform.isAndroid
              ? AndroidDecoder(settings:store,memoryMiB:memoryMiB,hardware: store.preference('hardware') != false)
              : MpvDecoder(pictureSupported:iosPicture,settings:store,memoryMiB:memoryMiB,hardware: store.preference('hardware') != false),
          diskRewind:true,
          detachedPlayer:Platform.isWindows || Platform.isLinux
              ? () => MpvDecoder(settings:store,memoryMiB:memoryMiB,hardware:store.preference('hardware')!=false,standalone:true) : null,
          software: () => Platform.isAndroid
              ? AndroidDecoder(settings:store,memoryMiB:memoryMiB,hardware: false)
              : MpvDecoder(pictureSupported:iosPicture,settings:store,memoryMiB:memoryMiB,hardware: false),
          display: (decoder, fit) => decoder is AndroidDecoder
              ? decoder.display(fit: fit)
              : (decoder as MpvDecoder).display(fit: fit),
          wallDisplay:Platform.isWindows
              ? (decoder,fit)=>(decoder as MpvDecoder).display(fit:fit,wall:true) : null,
          openFile: host.media,
          manageTv: (context) => host.tv(context, tv),
          transfer: host.transfer,
          transferItem:(context,index)=>host.transfer(context,command:index),
          wallpapers: _BackgroundStore(host,tv),
          receiveText:_phoneInput,
          translation:translationHost,
          alerts:alerts,
        );
        Room? initial=DesktopShell.openingRoom(catalog);
        if (!secondary && args.isNotEmpty && !Platform.isAndroid && !Platform.isIOS) {
        initial=await _desktopArguments(args,shares,documents)??initial;
      }
      runApp(PureClient(services,initial:initial,onPresented:(data) {
          if (!data) {
            desktop?.afterFrame();
            if (!secondary) unawaited(host.guide.syncSources().catchError((Object _){ }));
          }
          unawaited(DesktopShell.presentContent(data));
        }));
      }
      await _startupStep('加载字体和主界面',present);
    }
    await _startupStep('恢复录制和窗口',attachWindow);
  });

/// RAM budget tier for both media buffers and the wall decoder limit.
/// A platform classified as low RAM can have more physical memory.
Future<int?> _physicalMemoryMiB() async {
  if (Platform.isAndroid) {
    try {
      final tier=await const MethodChannel('astra/controls')
          .invokeMethod<int>('playbackMemoryMiB').timeout(const Duration(milliseconds:350));
      if(tier!=null && tier>0) return tier;
    } catch (_) { /* Older hosts can still provide the physical total. */ }
  }
  if (Platform.isAndroid || Platform.isLinux) {
    try {
      final text=await File('/proc/meminfo').readAsString();
      final kib=int.tryParse(RegExp(r'^MemTotal:\s+(\d+)\s+kB',multiLine:true)
          .firstMatch(text)?.group(1)??'');
      if (kib!=null && kib>0) return (kib+1023)~/1024;
    } catch (_) {
      // Some Android devices hide procfs. Use the moderate tier there.
    }
  }
  return Platform.isAndroid?4096:null;
}

int _wallCapacity(int? memoryMiB) {
  if (memoryMiB!=null && memoryMiB<=2048) return 2;
  if (memoryMiB!=null && memoryMiB<=4096) return 4;
  if(Platform.isAndroid || Platform.isIOS) return 4;
  final processors=Platform.numberOfProcessors;
  return processors>=8 ? 9 : processors>=6 ? 6 : 4;
}

/// Use a single handle for the length check and the read. In particular, a
/// changing document must not allocate an unbounded byte array after stat.
// Both the picked file and the expanded UTF-8 document are limited to
// 4 MiB. Check the container by its bytes, including content:// selections
// whose display name has no extension. Never send the file to a provider.
Future<String> _decodeFollowSelection(Uint8List bytes)=>Isolate.run(() {
  final data=WebTransport.unpack(bytes,limit:4194304);
  if (data.isEmpty || data.contains(0)) throw const FormatException();
  final text=utf8.decode(data);
  if (text.trim().isEmpty) throw const FormatException();
  return text;
});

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
  bool television=false;
  Future<bool> savePicture(Uint8List bytes,{bool preferGallery=false}) async {
    final name='PureLive-'+DateTime.now().microsecondsSinceEpoch.toString()+'.png';
    if (Platform.isAndroid && (television || preferGallery)) {
      try {
        final stored=await const MethodChannel('astra/host').invokeMethod<bool>('saveFrame',bytes);
        if (stored==true) return true;
        // A failed MediaStore write still permits an explicit destination.
      } on PlatformException {
        // Android 9 and older can save via an explicit document picker.
      }
    }
    return await FilePicker.saveFile(fileName:name,bytes:bytes,mimeType:'image/png')!=null;
  }

  final remoteControls = MediaControls();
  final remoteChanges = ValueNotifier<int>(0);
  late final mediaRemote = MediaRemote(remoteControls,() => remoteChanges.value++,
      directory: const BonjourDirectory());
  Future<void> showRemote(BuildContext context,{bool mirror=false}) async {
    if (!recorder.owner) {
      notice(context,'请在主窗口管理遥控与镜像');
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(
        settings:RouteSettings(name:mirror?'/screen_mirror':'/playback_remote'),
        builder:(_)=>handsetPage(mirror:mirror)));
  }

  Widget handsetPage({bool mirror=false}) {
    remoteControls.stop=mediaRemote.stop;
    return _HandsetPage(this,mirror:mirror);
  }
  late final guide = ChannelGuide(store, net);
  late final vault = SealedStore(store,DeviceCipher(root));
  late final accounts = AccountBook(vault,web:net);
  late final twitchAccess=TwitchReadAccess(vault,store);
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

  Future<List<Directory>?> _olderFolders(bool browse) async {
    if (browse) {
      if (Platform.isAndroid) {
        try {
          final folder=await const MethodChannel('astra/host').invokeMethod<String>('olderRecordings');
          return folder==null?null:[Directory(folder)];
        } on PlatformException catch (error) {
          throw Failure(Problem.unavailable,error.message??'旧录制目录暂不可用');
        }
      }
      final chosen=await FilePicker.pickDirectory(dialogTitle:'选择旧版录制文件夹');
      if (chosen==null) return null;
      if (chosen.scheme!='file') {
        throw const Failure(Problem.unavailable,'请选择可读取的本地录制文件夹');
      }
      return [Directory.fromUri(chosen)];
    }
    final places=<Directory>[Directory(root.parent.path+'/Records')];
    if (Platform.isAndroid || Platform.isIOS) {
      try {
        // Resolve Documents again after each iOS container relocation.
        final old=await getApplicationDocumentsDirectory();
        places.add(Directory(old.path+'/PURE_LIVE/RECORDS'));
      } catch (_) { /* Other app-owned volumes can still be scanned. */ }
    }
    if (Platform.isAndroid) {
      try {
        final cards=await getExternalStorageDirectories();
        if (cards!=null) {
          for (final card in cards) {places.add(Directory(card.path+'/Records'));}
        }
      } catch (_) { /* The primary volume is also checked separately. */ }
      try {
        final card=await getExternalStorageDirectory();
        if (card!=null) places.add(Directory(card.path+'/Records'));
      } catch (_) { /* Keep private recordings available offline. */ }
    }
    if (Platform.isWindows) {
      final root=File(Platform.resolvedExecutable).parent.path;
      places.add(Directory(root+'/UserData/Records'));
      places.add(Directory(root+'/AppData/RECORDS'));
    }
    return places;
  }

  String? _recordingLibrary(File source) {
    final roots=store.preference('recordLibraries');
    if (roots is! List) return null;
    var directory=source.absolute.parent;
    for (var i=0;i<4;i++) {directory=directory.parent;}
    return roots.contains(directory.path)?directory.path:null;
  }

  Future<String?> exportFile(Uri path) async {
    final from = File.fromUri(path);
    final name = from.uri.pathSegments.last;
    final text=name.endsWith('.xml') || name.endsWith('.jsonl');
    final saved=text?'已导出录制弹幕':'已导出录制';
    if (Platform.isIOS) {
      try {
        final done=await const MethodChannel('astra/files').invokeMethod<bool>('exportRecording',from.path);
        return done==true?saved:null;
      } on PlatformException catch (e) {
        // Keep paths and arbitrary platform diagnostics out of status text.
        final reason=e.code=='busy'?'正在导出其他文件':
            e.code=='presenting'?'请先关闭当前系统面板':
            e.code=='archive' && e.message=='录制位置无效'?'录制位置无效':'录制文件暂不可用';
        throw Failure(Problem.unavailable,reason);
      }
    }
    if (Platform.isAndroid) {
      final action = await const MethodChannel('astra/host')
          .invokeMethod<Object>('export', {'input': from.path,'library':_recordingLibrary(from)});
      return action == 'downloads'
          ? '已导出至 Download/PureLive'
          : action == true
          ? saved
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
      return saved;
    } catch (_) {
      if (await dest.exists()) await dest.delete();
      rethrow;
    }
  }

  Future<Room?> media() async {
    final file = await pick(FileType.video);
    return file == null ? null : DirectSource.media(file.absolute.uri);
  }

  /// Handle only an explicitly selected HTTP(S) action. The UI owns the
  /// input revision, route and replacement prompt. A late download must
  /// not commit to a changed playlist or a different search.
  Future<bool> handleLink(BuildContext ctx,Uri address,LinkOperation action,String name,
      bool Function() current) async {
    bool active()=>ctx.mounted && current();
    if (!active()) return false;
    final kind=SharedText.resource(address);
    if (kind==null || kind==LinkResource.retired) return false;
    if (action==LinkOperation.browser) {
      if (kind!=LinkResource.web) return false;
      return launchUrl(address,mode:LaunchMode.externalApplication);
    }
    if (name.isEmpty || name.length>120 || name.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
      throw const Failure(Problem.malformed,'名称需在 1 至 120 字内');
    }
    if (action==LinkOperation.playlist) {
      if (kind==LinkResource.schedule) return false;
      var imported=false;
      await addChannels(ctx,(fn){fn();imported=true;},true,
          address:address,requestedName:name,current:active);
      return imported;
    }
    if (kind==LinkResource.playlist) return false;
    return _importGuide(ctx,address,name,active);
  }

  Future<bool> _importGuide(BuildContext ctx,Uri? address,String name,bool Function() active,
      {SharedDocument? document,ValueChanged<int>? progress}) async {
    if (!active() || (address==null)==(document==null)) return false;
    if (name.isEmpty || name.length>120 || name.contains(RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]'))) {
      throw const Failure(Problem.malformed,'名称需在 1 至 120 字内');
    }
    final slot=guide.guideSlot(name,feed:address,fileName:document?.name);
    final prior=slot.before;
    if (prior!=null) {
      final message=[prior.label,
        if (document!=null && prior.feed!=null) ClientWords.of(ctx,'替换为本地文件后，将停止同步原订阅。')].join('\n');
      if (!await confirm(ctx,ClientWords.of(ctx,'替换现有节目源？'),message,replacing:true)) return false;
    }
    if (!active()) return false;
    try {
      final local=document==null?null:await document.read(active,progress!);
      if (!active()) return false;
      final saved=await guide.addGuide(name,slot:slot,current:active,
          feed:address,local:local,fileName:document?.name);
      if (!saved && active()) throw const Failure(Problem.cancelled,'同步设置已更改，请重新打开');
      return saved;
    } on Failure {
      rethrow;
    } catch (_) {
      throw const Failure(Problem.unavailable,'节目单更新失败，原数据已保留');
    }
  }

  Future<bool> importDocument(BuildContext ctx,SharedDocument item,String label,
      bool Function() current,ValueChanged<int> progress) async {
    bool active()=>ctx.mounted && current();
    if (!active()) return false;
    if (item.problem!=null) throw const Failure(Problem.malformed,'无法打开所选文件');
    if (item.kind==LinkResource.schedule) {
      return _importGuide(ctx,null,label,active,document:item,progress:progress);
    }
    var saved=false;
    await addChannels(ctx,(fn){fn();saved=true;},false,requestedName:label,
        documentFile:item,progress:progress,current:active);
    return saved;
  }

  Future<void> addChannels(
    BuildContext ctx,
    StateSetter refresh,
    bool network,{String? pasted,String? filename,Uri? address,String? requestedName,
        bool Function()? current,SharedDocument? documentFile,ValueChanged<int>? progress}
  ) async {
    bool active()=>ctx.mounted && current?.call()!=false;
    if (!active()) return;
    final known=requestedName==null?null:guide.playlistSlot(requestedName,
        fileName:documentFile?.name??address?.pathSegments.lastOrNull);
    try {
      String raw, label;
      Uri? base;
      if (documentFile!=null) {
        label=documentFile.name;
        final bytes=await documentFile.read(active,progress!);
        if (!active()) return;
        raw=await guide.decodePlaylist(bytes);
      } else if (pasted != null) {
        label = '粘贴的播放列表';
        raw = pasted;
      } else if (filename!=null) {
        final path=filename.trim();
        final quoted=path.length>=2 && (path.startsWith('"') || path.startsWith("'")) &&
            path.endsWith(path[0]);
        final file=File(quoted?path.substring(1,path.length-1):path);
        if (!file.isAbsolute || !RegExp(r'\.(m3u8?|txt)$',caseSensitive:false).hasMatch(file.path) ||
            !await file.exists()) throw const FormatException('请填写可读取的 M3U、M3U8 或 TXT 文件完整路径');
        raw=await guide.decodePlaylist(await _readSelection(file,16*1024*1024));
        label=file.uri.pathSegments.last;
        if (_localFolders) store.setPreference('m3uDirectory',file.parent.path);
      } else if (network) {
        if (address!=null) {
          base=address;
        } else {
          final input=await ask(ctx,'添加播放列表','https://…/channels.m3u');
          if (input==null || input.isEmpty || !active()) return;
          base=Uri.parse(input);
        }
        final leaf=base.pathSegments.lastOrNull??'';
        label=RegExp(r'^[^\\/?#\x00-\x1f]{1,114}\.(m3u8?|txt)$',caseSensitive:false).hasMatch(leaf)
            ?leaf:base.host;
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
      if (!active()) return;
      final name=requestedName??await ask(ctx,ClientWords.of(ctx,'播放列表名称'),'如「家庭电视」',
          initial:SharedDocument.suggestedName(label));
      if (name==null || name.isEmpty || !active()) return;
      final fileName=base?.pathSegments.lastOrNull??(pasted==null?label:null);
      final slot=guide.playlistSlot(name,fileName:fileName);
      final id=slot.id;
      if (name.length>120 || name.contains(RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]'))) {
        throw const Failure(Problem.malformed,'名称需在 1 至 120 字内');
      }
      final prior=slot.before;
      if (known!=null && slot!=known) {
        throw const FormatException('同步设置已更改，请重新打开');
      }
      final decoded=await PlaylistSource.inspectImport(raw,id,base:base);
      if (!active()) return;
      final channels=decoded.rooms;
      final datagrams=channels.where((c)=>const {'rtp','udp'}.contains(c.link?.scheme)).toList();
      if (datagrams.isNotEmpty) {
        final rtp=datagrams.where((channel)=>channel.link?.scheme=='rtp').length;
        final accepted=await showDialog<bool>(context:ctx,builder:(d)=>AlertDialog(scrollable:true,
          title:const Text('组播导入预览'),content:SizedBox(width:490,child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
              Text('已识别 RTP '+rtp.toString()+' 路、UDP '+(datagrams.length-rtp).toString()+' 路。'),
              const SizedBox(height:8),
              const Text('尚未试播。组播频道需要连接提供这些频道的局域网，播放还取决于路由设备和播放器支持。'),
              const SizedBox(height:10),
              for(final channel in datagrams.take(10))
                ListTile(dense:true,title:Text(channel.name,maxLines:1,overflow:TextOverflow.ellipsis),
                    trailing:Text(channel.link!.scheme.toUpperCase())),
              if(datagrams.length>10) Text('其余 '+(datagrams.length-10).toString()+' 路将一同导入。'),
            ])),
          actions:[
            TextButton(autofocus:true,onPressed:()=>Navigator.pop(d,false),child:const AstraText('取消')),
            FilledButton(onPressed:()=>Navigator.pop(d,true),child:const Text('继续导入')),
          ]));
        if (accepted!=true || !active()) return;
      }
      if (prior!=null || decoded.skipped>0) {
        final summary=ClientWords.of(ctx,'可导入 {count} 个频道',args:{'count':channels.length});
        final skipped=decoded.skipped==0?'':ClientWords.of(ctx,'已跳过 {count} 个无效条目',
            args:{'count':decoded.skipped});
        final ok=await confirm(ctx,ClientWords.of(ctx,prior!=null?'替换同名的播放列表？':'导入播放列表'),
          [if(prior!=null) prior.label,summary,if (skipped.isNotEmpty) skipped,
            if(base==null && prior?.remote==true) ClientWords.of(ctx,'替换为本地文件后，将停止同步原订阅。')
          ].join('\n'),replacing:prior!=null);
        if (!ok || !active()) return;
      }
      final format=decoded.format.isNotEmpty?decoded.format:
          fileName?.toLowerCase().endsWith('.txt')==true?'txt':'m3u';
      if (!active()) return;
      if (guide.playlistSlot(name,fileName:fileName)!=slot ||
          !guide.importPlaylist(id,name,channels,subscription:base,expected:prior,
              fileName:fileName,format:format)) {
        throw const FormatException('同步设置已更改，请重新打开');
      }
      refresh(() {});
    } catch (e) {
      if (documentFile!=null) rethrow;
      if (active())
        await showDialog<void>(
          context: ctx,
          builder: (c) => AlertDialog(
            title: const AstraText('未导入播放列表'),
            content: Text(
              ClientWords.of(c,e is Failure?e.description:e is FormatException ? e.message : '请检查播放列表地址、文件编码或网络。'),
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

  Future<void> tv(BuildContext context,bool deviceTv) async {
    final page=channelPage(deviceTv);
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(
        settings:const RouteSettings(name:'/iptv'),builder:(_)=>page));
  }

  Widget channelPage(bool deviceTv) {
    final wide=store.useTelevision(deviceTv);
    var loading = true;
    Future<void> readChannels() async {
      try {
        await guide.ensureChannels();
      } catch (_) {
        guide.error ??= '频道读取失败，可重新同步。已有列表已保留。';
      }
    }
    bool started = false;
    final panel = StatefulBuilder(
      builder: (ctx, refresh) {
        if (!started) {
          started = true;
          unawaited(readChannels().then<void>((_) {
            if (ctx.mounted) refresh(() => loading = false);
          }));
        }
        final metadata=store.televisionSources();
        final counts=(
          lists:metadata.where((row)=>!row.guide).length,
          channels:metadata.where((row)=>!row.guide).fold<int>(0,(n,row)=>n+row.channels),
          programmes:metadata.where((row)=>row.guide).fold<int>(0,(n,row)=>n+row.programmes),
        );
        String text(String key)=>ClientWords.of(ctx,key);
        Future<void> run(Future<void> Function() job) async {
          if (loading) return;
          refresh(() {
            loading=true;
            guide.error=null;
            guide.syncReport=null;
          });
          try {
            await job();
          } catch (error) {
            if (ctx.mounted) notice(ctx,text(error is Failure?error.description:'导入失败，原有内容已保留'));
          } finally {
            if (ctx.mounted) refresh(() => loading = false);
          }
        }

        final snapshot=_selection;
        final shownLists={for(final row in metadata) if (!row.guide) row.scope:row};
        void selectList(String key) {
          if (loading || !ctx.mounted || ModalRoute.of(ctx)?.isCurrent==false) return;
          final present=store.televisionSources().where((row)=>!row.guide && row.scope==key).firstOrNull;
          if (snapshot.active!=guide.current || present==null || shownLists[key]!=present) {
            refresh((){});
            notice(ctx,text('同步设置已更改，请重新打开'));
            return;
          }
          guide.select(key);
          Navigator.pop(ctx);
        }
        final entries=<TvSourceEntry>[
          for(final row in metadata) (
            key:row.scope,title:_sourceLabel(ctx,row),detail:_sourceDetail(ctx,row,snapshot:snapshot),
            current:!row.guide && row.scope==snapshot.active,guide:row.guide,
            manage:()=>unawaited(_manageSource(ctx,row,tv:wide,refresh:refresh,busy:()=>loading,run:run)),
          ),
        ];
        final toggles=<String,({String label,bool active,VoidCallback flip})>{
          'all':(label:text('允许自动同步'),active:guide.master,flip:()=>guide.setMaster(!guide.master)),
          if(guide.canSync) 'playlist.'+guide.current:(label:text('自动同步当前播放列表'),
              active:guide.auto,flip:guide.toggleSync),
          if(!store.sharedGuideRemoved) 'shared':(label:text('自动同步默认节目单'),active:guide.guideEnabled('shared'),
              flip:()=>guide.toggleGuide('shared')),
          for(final entry in metadata)
            if(entry.guide && !entry.builtin && entry.remote) 'source.'+entry.scope:(
              label:text('自动同步')+' · '+entry.label,active:entry.automatic,
              flip:()=>guide.toggleGuide(entry.scope)),
        };
        void flip(String key) {
          if(!ctx.mounted || loading || !toggles.containsKey(key)) return;
          try {
            refresh(toggles[key]!.flip);
          } catch (_) {
            notice(ctx,text('同步设置保存失败'));
          }
        }
        final visible=preferenceRules['hotAreasList']!.normalize(store.preference('hotAreasList')) as List;
        final actions = <String, VoidCallback>{
          if (!visible.contains('iptv')) text('启用网络电视'):()=>run(() async {
            final current=preferenceRules['hotAreasList']!.normalize(store.preference('hotAreasList')) as List;
            if (!current.contains('iptv')) {
              store.setPreference('hotAreasList',<String>[...current.whereType<String>(),'iptv']);
            }
          }),
          store.playlists.containsKey(ChannelGuide.builtin)
              ? text('更新内置频道')
              : text('恢复内置频道'): () =>
              run(() => guide.reload(channels: true)),
          text('粘贴播放列表'):() => run(()=>_importText(ctx,refresh)),
          if (!Platform.isIOS) text('输入文件路径'):()=>run(() async {
            final value=await ask(ctx,text('输入文件路径'),text('本机可读取的 M3U、M3U8 或 TXT 文件'));
            if (value==null || value.isEmpty || !ctx.mounted) return;
            await addChannels(ctx,refresh,false,filename:value);
          }),
          if (guide.current.isNotEmpty) text('管理频道'):() => _stations(ctx,refresh),
          if (store.playlists.length>1)
            text('热门页显示')+' · '+(store.playlists[guide.popular]??text('默认')):()=>_popularScope(ctx,refresh),
          if (store.importedGuides.isNotEmpty) ...{
            text('默认节目源')+' · '+(store.importedGuides[store.defaultGuide]??text('自动')):()=>_defaultSource(ctx,refresh),
            if (guide.current.isNotEmpty) text('当前列表的节目源'):() => _guideSources(ctx,refresh),
          },
          text('同步间隔')+' · '+guide.syncHours.toString()+' '+text('小时'):() => _interval(ctx,refresh),
          text('IPTV 用户代理'):() => _agent(ctx,refresh),
          if (guide.canSync && guide.current != ChannelGuide.builtin)
            text('同步当前播放列表'): () => run(() => guide.sync(guide.current)),
          text('同步全部网络来源'):()=>run(()=>guide.syncSources(manual:true)),
          text(store.sharedGuideRemoved?'恢复默认节目单':'更新默认节目单'): () => run(guide.reloadDefault),
          text('添加节目源'):() => run(() async {
            final raw = await ask(ctx,text('添加节目源'),'XMLTV / JSON · HTTP 或 HTTPS');
            if (!ctx.mounted || raw == null || raw.isEmpty) return;
            final uri = Uri.parse(raw);
            if (!['https','http'].contains(uri.scheme) || uri.userInfo.isNotEmpty || uri.host.isEmpty) {
              notice(ctx,'节目源需使用 HTTP 或 HTTPS 链接');
              return;
            }
            final label = await ask(ctx,'节目源名称','输入名称',initial:uri.host);
            if (!ctx.mounted || label == null || label.isEmpty) return;
            await _importGuide(ctx,uri,label,()=>ctx.mounted && ModalRoute.of(ctx)?.isCurrent!=false);
          }),
          text('从文件添加节目源'):()=>run(() async {
            final origin=ModalRoute.of(ctx);
            bool current()=>ctx.mounted && origin?.isCurrent!=false;
            await document<void>(SharedDocument.maxBytes(LinkResource.schedule),(file,leaf) async {
              if (!current()) return;
              if (!SharedDocument.validName(leaf) || SharedDocument.kindOf(leaf)!=LinkResource.schedule) {
                notice(ctx,text('请选择 XML、GZ 或 JSON 节目单'));
                return;
              }
              final size=await file.length();
              if (!current()) return;
              if (size<=0 || size>SharedDocument.maxBytes(LinkResource.schedule)) {
                notice(ctx,text(size<=0?'无法打开所选文件':'节目单超过 48 MB'));
                return;
              }
              final label=await ask(ctx,text('节目源名称'),text('输入名称'),
                  initial:SharedDocument.suggestedName(leaf));
              if (!current() || label==null || label.isEmpty) return;
              final item=SharedDocument(leaf,size,(active,_) async {
                if (!active()) throw const Failure(Problem.cancelled,'操作已取消');
                final bytes=await _readSelection(file,SharedDocument.maxBytes(LinkResource.schedule));
                if (bytes.length!=size) throw const Failure(Problem.cancelled,'文件已变化，请重新打开');
                return bytes;
              });
              final applied=await _importGuide(ctx,null,label,current,document:item,progress:(_){});
              if (applied && current()) notice(ctx,text('已导入节目单'));
            });
          }),
          if (guide.current.isNotEmpty)
            text(text('导入节目单')): () => run(() async {
              final scope=guide.current;
              final original=store.playlistRevision(scope);
              if (original==null) return;
              final cache=store.guideCacheRevision(scope);
              final route=ModalRoute.of(ctx);
              bool active()=>ctx.mounted && route?.isCurrent!=false && guide.current==scope &&
                  store.playlistRevision(scope)==original && store.guideCacheRevision(scope)==cache;
              const limit=48*1024*1024;
              final data=await document<Uint8List>(limit,(file,_)=>_readSelection(file,limit));
              if (data==null || !ctx.mounted) return;
              await guide.loadGuide(data,scope:scope,active:active);
              if (ctx.mounted) notice(ctx,text('已导入节目单'));
            }),
        };
        if (wide)
          return TelevisionLists(
            items: store.playlists,
            actions: actions,
            toggles:{for(final pair in toggles.entries) pair.key:(
              label:pair.value.label,active:pair.value.active,flip:()=>flip(pair.key))},
            busy:loading,
            counts:counts,sources:entries,progress:guide.syncProgress,
            summary:loading?'':guide.error??guide.syncReport??'',
            current:snapshot.active,
            onImport: (network) => run(()=>addChannels(ctx, refresh, network)),
            onSelect:selectList,
            onDelete:(key) async {
              final row=shownLists[key];
              if (loading || row==null || !ctx.mounted) return;
              final current=store.sourceGuard(key,guide:false);
              if (!await confirm(ctx,'移除播放列表？',row.label,replacing:true) || !ctx.mounted || loading) return;
              await run(() async {
                if (!store.televisionSources().contains(row)) {
                  throw const Failure(Problem.cancelled,'同步设置已更改，请重新打开');
                }
                guide.remove(key,current:current);
              });
            },
          );
        return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          TvSourceSummary(counts,busy:loading,progress:guide.syncProgress),
          Expanded(child:ListView(primary:false,children: [
            for(final entry in entries)
              ListTile(key:ValueKey((entry.guide,entry.key)),enabled:!loading,
                leading:Icon(entry.guide?Icons.event_note:entry.current?Icons.check:Icons.playlist_play),
                title:Text(entry.title,maxLines:2,overflow:TextOverflow.ellipsis),
                subtitle:Text(entry.detail),onLongPress:loading?null:entry.manage,
                onTap:loading?null:entry.guide?entry.manage:()=>selectList(entry.key),
                trailing:IconButton(tooltip:text('更多'),onPressed:loading?null:entry.manage,
                    icon:const Icon(Icons.more_horiz))),
            const Divider(),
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

            ListTile(
              leading: const Icon(Icons.link),
              title: const AstraText('从链接导入'),
              onTap:loading?null:()=>run(()=>addChannels(ctx,refresh,true)),
            ),
            ListTile(
              leading: const Icon(Icons.file_open),
              title: const AstraText('从文件导入'),
              onTap:loading?null:()=>run(()=>addChannels(ctx,refresh,false)),
            ),
          ])),
        ]);
      },
    );
    return wide?panel:
      Scaffold(appBar:AppBar(title:const AstraText('IPTV 直播源')),body:SafeArea(
        child:Align(alignment:Alignment.topCenter,child:ConstrainedBox(
          constraints:const BoxConstraints(maxWidth:760),child:panel))));
  }

  Future<bool> confirm(BuildContext ctx, String title, String content,{bool replacing=false,Set<Route<dynamic>>? routes}) async =>
      await _transferDialog<bool>(routes:routes,
        context: ctx,
        builder: (c) => AlertDialog(scrollable:true,
          title: Text(title),
          content: Text(content),
          actions: [
            TextButton(autofocus:replacing,
              onPressed: () => _closeBackupDialog<bool>(c),
              child: const AstraText('取消'),
            ),
            FilledButton(
              style:replacing ? FilledButton.styleFrom(backgroundColor:Theme.of(c).colorScheme.error,
                  foregroundColor:Theme.of(c).colorScheme.onError) : null,
              onPressed: () => _closeBackupDialog<bool>(c, true),
              child: replacing?const AstraText('确认替换'):const AstraText('确认'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _saveBackup(BuildContext ctx,int action,{bool managed=false}) async {
    final follows=action==2;
    final compressed=action==4;
    try {
      String? folder=await _lastDirectory('backupDirectory');
      if (!ctx.mounted) return;
      var settings=store.preference('backupContents')!='data';
      var includeTv=false,includeWall=false,includeInteractions=false,protect=false;
      final hasInteractions=!follows && store.hasInteractionBackup;
      final available=!follows && store.hasTvBackup;
      final hasWall=!follows && store.hasWallBackup;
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
              const Text('默认排除账号。网络电视需每次单独勾选，独立直链与录制文件留在本机。'),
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
                  onTap:choosing?null:()=>refresh((){
                    settings=mode;
                    if (!mode) {includeTv=false;includeWall=false;}
                  })),
              if (hasInteractions)
                _InteractionBackupChoice(includeInteractions,choosing?null:(v)=>refresh(()=>includeInteractions=v)),
              if (settings && hasWall)
                _WallLayoutChoice(includeWall,choosing?null:(v)=>refresh(()=>includeWall=v)),
              if (settings && available)
                _TvAttachmentSwitch(includeTv,choosing?null:(v)=>refresh(()=>includeTv=v),encrypted:protect),
              _AccountAttachment(protect,choosing?null:(v)=>refresh(()=>protect=v)),
              if (managed) const ListTile(title:Text('保存到本机的应用专用目录')),
              if (_localFolders && !managed) ListTile(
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
              FilledButton(onPressed:choosing?null:()=>_closeBackupDialog<bool>(sheet,settings),
                child:Text(protect?'设置口令并保存 .plb':compressed?'保存压缩备份':'保存 JSON 备份')),
            ]),
          )));
        if (choice==null || !ctx.mounted) return;
        settings=choice;
      }
      const limit=32*1024*1024;
      final Uint8List bytes;
      if (protect) {
        bool current()=>ctx.mounted && !mirror.occupied;
        if (!current()) { notice(ctx,'请先结束屏幕共享');return; }
        final lock=await _newBackupLock(ctx,current);
        if (lock==null) return;
        try {
          if (!current()) return;
          bytes=await backups.localArchive(lock,includeSettings:settings,
              includeTv:includeTv,includeWall:includeWall,includeInteractions:includeInteractions);
        } finally {
          lock.dispose();
        }
        if (!current()) return;
      } else {
        final raw=utf8.encode(follows?store.exportFavorites():store.exportProfile(
            includeSettings:settings,includeTv:includeTv,includeWall:includeWall,
            includeInteractions:includeInteractions));
        if (raw.length>limit) {
          notice(ctx,includeTv?'备份超过 32 MB，请取消网络电视或减少频道后再试':'备份超过 32 MB，请先单独导出关注列表');
          return;
        }
        bytes=compressed ? await Isolate.run(()=>Uint8List.fromList(gzip.encode(raw))) : raw;
      }
      if (!ctx.mounted) return;
      if (bytes.length>limit) {notice(ctx,'压缩文件超过 32 MB，请选择 JSON 格式');return;}
      final now=DateTime.now();
      final stamp=now.toIso8601String().substring(0,19).replaceAll(':','').replaceFirst('T','-')+
          (managed?'-'+(now.microsecondsSinceEpoch%1000000).toString().padLeft(6,'0'):'');
      final kind=follows?'favorites':settings?'profile':'data';
      final fileName='PureLive-'+kind+'-'+stamp+(protect?'.plb':compressed?'.json.gz':'.json');
      if (managed) {
        await _writeLocal(fileName,bytes);
        if (!follows) {
          try { store.setPreference('backupContents',settings?'settings':'data'); }
          catch (_) {
            if (ctx.mounted) notice(ctx,'本机备份已保存，未记住本次选择');
            return;
          }
        }
        if (ctx.mounted) notice(ctx,'本机备份已保存');
        return;
      }
      final location=await FilePicker.saveFile(initialDirectory:folder,fileName:fileName,bytes:bytes);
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
      if (ctx.mounted) notice(ctx,follows?'已导出关注列表':includeTv?'已备份资料、设置和网络电视':
          settings?'已备份应用数据与设置':'已备份应用数据');
    } on Failure catch (e) {
      if (ctx.mounted) notice(ctx,e.description);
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
              title: AstraText(entry.$2),
              onTap: () => Navigator.pop(s, entry.$1),
            ),
          if (_localFolders)
            ListTile(title:const AstraText('选择旧版资料目录'),
              subtitle:const AstraText('从安装目录或资料目录中选择要预览的文件。'),
              onTap:()=>Navigator.pop(s,8)),
        ],
      ),
    );
    if (action == null || !ctx.mounted) return;
    try {
      if (action==8) {
        if (_localFolders) await _openLegacyDirectory(ctx);
        return;
      }
      if (action==7) {
        await Navigator.push<void>(ctx,MaterialPageRoute(builder:(_)=>_LocalBackups(this)));
        return;
      }
      if (action == 6) {
        await Navigator.push(ctx,MaterialPageRoute<void>(settings:const RouteSettings(name:'/remote_sync'),
            builder:(_) => _SyncPage(this)));
        return;
      }
      if (action == 5) {
        await Navigator.push(ctx,MaterialPageRoute<void>(settings:const RouteSettings(name:'/web_dav_page'),
            builder:(_) => _DavPage(this)));
        return;
      }
      if (action >= 2) {
        await _saveBackup(ctx,action);
        return;
      }
      final plan=await _readBackup(ctx,action==1);
      if (plan==null || !ctx.mounted) return;
      await preview(ctx,plan,televisionOnly:plan.classic==ClassicImport.television);
    } on Failure catch (error) {
      if (ctx.mounted) notice(ctx,error.description);
    } catch (_) {
      if (ctx.mounted) notice(ctx,'读取未完成，请核对文件内容和版本');
    }
  }

  Future<bool> preview(BuildContext ctx,TransferPlan plan,{bool Function()? valid,
      Set<Route<dynamic>>? routes,TransferPlan? original,bool replaceSelected=false,bool televisionOnly=false,
      bool interactionsSelected=false}) async {
    try {
      Set<String> platformIds(Iterable<Room> rooms)=>{for(final item in rooms)
        if(!const {'direct','file','iptv'}.contains(item.id.source)) item.id.key};
      final full=original??plan;
      // Keep optional imports when changing ordinary sections. Recompute
      // availability and request a fresh decision for destructive conflicts.
      var withLocalEvents=false,withTv=televisionOnly;
      var withInteractions=interactionsSelected && plan.interactions.isNotEmpty;
      var withSearch=false,withSearchScope=false,withLayout=false,withTvLayout=false;
      bool hasActivity()=>withSearch || withSearchScope || withLayout || withTvLayout;
      var withServers=false,withRecordings=false,withMusic=false;
      final videoParts=<VideoImportPart>{};
      while (true) {
        final counts=plan.sections;
        String label(String key)=>ClientWords.of(ctx,key);
        final labels=counts.keys.map((part)=>label(part.title)).join(' / ');
        final review=store.reviewTransfer(plan,replacing:replaceSelected);
        final blockedReplacement=replaceSelected && counts.keys.any(review.replacementConflicts.contains);
        final retained=review.retainedTagCount==0?'':ClientWords.of(ctx,
            '仍在本机使用的 {count} 个标签会保留名称和说明。',args:{'count':review.retainedTagCount});
        // The store has already committed when these listeners run. Refresh
        // each independently and never report a rolled-back import on failure.
        bool finish(String message,List<void Function()> refresh,{int skipped=0}) {
          var retry=false;
          for (final effect in refresh) {
            try { effect(); } catch (_) { retry=true; }
          }
          if (ctx.mounted) {
            try {
              final result=retry?label('已导入，部分内容需重启应用后刷新。'):label(message);
              final details=skipped>0?ClientWords.of(ctx,'已按上限跳过 {count} 条历史',args:{'count':skipped}):'';
              notice(ctx,details.isEmpty?result:result+' · '+details);
            } catch (_) { /* The presenting route may have closed. */ }
          }
          return true;
        }
        _RestoreSelection? selection;
        final picks=_RestoreChoices();
        final device=platformIds(store.favorites),incoming=platformIds(plan.favorites);
        final overlap=device.intersection(incoming).length-review.sameIdConflicts+review.matchedFollows;
        final combined=device.length+incoming.length-overlap-review.ambiguousFollows;
        final lost=device.difference(incoming).length;
        final alertChanges=[
          if (review.alertImpact.removed>0)
            ClientWords.of(ctx,'替换后将移除 {count} 个房间的单独提醒。',args:{'count':review.alertImpact.removed}),
          if (review.alertImpact.pauses) label('移除最后一个提醒对象后将暂停提醒。'),
        ];
        final summary=[
          if (plan.classic==ClassicImport.settings || plan.classic==ClassicImport.partialSettings)
            ClientWords.of(ctx,'旧版普通数据可合并，登录资料留在原设备。'),
          if (plan.classic==ClassicImport.partialSettings)
            ClientWords.of(ctx,'部分旧记录损坏或不兼容，仅合并可读取的内容。'),
          if (replaceSelected) label('替换所选内容')+' · '+labels
          else if (incoming.isNotEmpty)
            label('重复关注')+' '+overlap.toString()+' · '+label('默认合并，重复项优先保留本机资料。'),
          if (review.ambiguousFollows>0)
            ClientWords.of(ctx,'合并时将跳过 {count} 个主播身份冲突的小红书房间及对应标签。',
                args:{'count':review.ambiguousFollows}),
          if (review.sameIdConflicts>0)
            label('平台关注')+' · '+label('场次返回的主播资料有冲突')+' · '+label('仅可合并'),
          if (review.historyConflicts>0)
            label('观看历史')+' · '+label('场次返回的主播资料有冲突')+' · '+
                (replaceSelected?label('仅可合并'):label('已跳过')+' '+review.historyConflicts.toString()),
          if (review.hasAlertConflicts)
            label('开播提醒')+' · '+label('场次返回的主播资料有冲突')+' · '+
                label(replaceSelected?'仅可合并':'已跳过'),
          if (review.hasTagConflicts)
            label('关注标签')+' · '+label('场次返回的主播资料有冲突')+' · '+label('仅可合并'),
          if (review.keepsAlertScope)
            label('合并设置时保留本机开播提醒开关和范围。'),
          if (!replaceSelected && review.previouslyImported)
            ClientWords.of(ctx,'这份备份曾导入过。再次合并会补齐缺项，保留本机已有修改。'),
          if (retained.isNotEmpty) retained,
          if (plan.incomplete.contains(DataPart.tags))
            ClientWords.of(ctx,'标签编号缺失或冲突时，将跳过相关关联。'),
          if (!televisionOnly && counts.isNotEmpty) [
            label('应用设置')+' '+plan.settings.length.toString(),
            label('房间备注')+' '+plan.notes.length.toString(),
            label('关联直播间')+' '+plan.groups.length.toString(),
            label('带标签的房间')+' '+plan.tags.length.toString(),
          ].join(' · '),
          if (plan.incomplete.isNotEmpty)
            label('仅可合并')+' · '+plan.incomplete.map((p)=>label(p.title)).join(' / '),
          if (plan.untouched.isNotEmpty) label('原库保留的数据表')+' · '+plan.untouched.length.toString(),
        ].join('\n');
        final tv = plan.television;
        final known=tv?.existingLists(store)??0;
        final renamed=tv?.renamedSources(store)??0;
        final activity=plan.activity;
        final canSearch=activity.canRestoreSearch(store),canLayout=activity.canRestoreWall(store);
        final canTvLayout=activity.canRestoreWall(store,tv:true);
        withLocalEvents=withLocalEvents && review.addedObservations>0;
        withInteractions=withInteractions && review.addedInteractions>0;
        final canSearchScope=activity.canRestoreSearchScope(store);
        withSearchScope=withSearchScope && canSearchScope;
        withSearch=withSearch && canSearch;
        withLayout=withLayout && canLayout;
        withTvLayout=withTvLayout && canTvLayout;
        var restrictTv=false,replaceTv=false;
        final replacement=televisionOnly && tv!=null?store.reviewTvReplacement(tv):null;
        final previous = plan.previous;
        final music=plan.music.preview(store);
        final video=plan.video.preview(store);
        videoParts.removeWhere((part)=>!video.counts.containsKey(part));
        withMusic=withMusic && music!=null && music.changed;
        final sources=recorder.recordSources;
        final importCount=plan.recording.rows.where((item) {
          final room=Room.read(item['room'] as Json);
          return sources.contains(room.id.source) && recorder[room.id]==null;
        }).length;
        withRecordings=withRecordings && importCount>0;
        final serverCount=plan.serverAddresses.length;
        withServers=withServers && serverCount>0;
        var restrict=false;
        bool closing=false;
        void decide(BuildContext dialog,{bool? followReplacement,_RestoreSelection? next,
            bool justTv=false,bool justFollows=false,bool overwriteTv=false}) {
          if (closing || !dialog.mounted || ModalRoute.of(dialog)?.isCurrent!=true) return;
          if (followReplacement==false && counts.isEmpty && videoParts.isEmpty &&
              !hasActivity() && !withRecordings && !withMusic &&
              !withServers && !withTv && !withInteractions && !withLocalEvents) {
            notice(dialog,ClientWords.of(dialog,'未选择要导入的记录'));
            return;
          }
          closing=true;
          selection=next;
          restrict=justFollows;
          restrictTv=justTv;
          replaceTv=overwriteTv;
          _closeBackupDialog<bool>(dialog,followReplacement);
        }
        final replace = await _transferDialog<bool>(routes:routes,
          context: ctx,
          builder: (c) => AlertDialog(
            title: AstraText(plan.classic==ClassicImport.television?'3.x 网络电视导入预览':'导入预览'),
            scrollable: true,
            content: SizedBox(width:500,child:Column(mainAxisSize:MainAxisSize.min,children:[
              // On small screens the action bar can hide optional choices
              // below the comparison. Keep private history opt-in and visible.
              if (activity.words.isNotEmpty)
                StatefulBuilder(builder:(_,refresh)=>_RestoreChoice(
                  title:label('搜索记录')+' · '+activity.words.length.toString(),
                  detail:label(canSearch?'只保留有效搜索词，排除链接。':'已保留本机的搜索记录或清空选择。'),
                  selected:withSearch,change:canSearch?(v)=>refresh(()=>withSearch=v):null)),
              if (activity.excluded.isNotEmpty)
                StatefulBuilder(builder:(_,refresh)=>_RestoreChoice(
                  title:label('搜索范围'),
                  detail:canSearchScope?ClientWords.of(ctx,'搜索时排除 {count} 个平台。',
                      args:{'count':activity.excluded.length}):label('已保留本机的搜索范围。'),
                  selected:withSearchScope,change:canSearchScope?(v)=>refresh(()=>withSearchScope=v):null)),
              if (canLayout || canTvLayout || withTv || importCount>0 ||
                  serverCount>0 || review.addedInteractions>0 || review.addedObservations>0)
                const AstraText('下方还有可单独选择的资料。'),
              if (counts.containsKey(DataPart.follows) || counts.containsKey(DataPart.history))
                _TransferComparison(local:device.length,incoming:incoming.length,
                combined:replaceSelected && counts.containsKey(DataPart.follows)
                    ? incoming.length : combined,history:review.historyCount,
                replacing:replaceSelected,importedHistory:plan.history.length),
              if (plan.history.isEmpty && plan.visits.isNotEmpty)
                Text(ClientWords.of(c,'另有 {count} 条观看时间记录，仅合并，不恢复房间卡片。',
                    args:{'count':plan.visits.length})),
              if (full.sections.isNotEmpty) ListTile(
                contentPadding:EdgeInsets.zero,leading:const Icon(Icons.checklist),
                title:Text(label('选择恢复内容')+' · '+ClientWords.of(c,'{count} 项',args:{'count':counts.length})),
                subtitle:labels.isEmpty?const AstraText('仅合并在预览页单独勾选的内容。'):
                    Text(labels,maxLines:3,overflow:TextOverflow.ellipsis),
                autofocus:blockedReplacement && TelevisionSettings.active(c),
                trailing:const Icon(Icons.chevron_right),
                onTap:() async {
                  final next=await _chooseRestore(c,full,counts.keys.toSet(),replaceSelected,
                      conflicts:review.replacementConflicts,routes:routes);
                  if (!c.mounted || next==null) return;
                  decide(c,next:next);
                }),
              if (summary.isNotEmpty) Text(summary,style:replaceSelected?TextStyle(color:Theme.of(c).colorScheme.error):null),
              if (!replaceSelected && plan.settings.keys.any(PortablePreferences.roomMaps.contains))
                Text(ClientWords.of(c,'逐个房间补齐画质、线路、音量和方向，保留本机已有值。')),
              if (replaceSelected && counts.containsKey(DataPart.settings))
                const Text('只替换备份里有的可迁移设置，保留设备目录、账号和本机专用配置。'),
              if (replaceSelected && counts.containsKey(DataPart.history))
                const Text('保留本地视频和网络电视记录，必要时扩大历史上限以容纳完整列表。'),
              if (!replaceSelected && (review.notes.isNotEmpty || review.associations.isNotEmpty || review.omitted>0))
                _RestoreOptions(review,picks,routes:routes),
              if (!plan.automation.empty)
                Text('轮播队列 ' + plan.automation.queue.length.toString() + ' 间，新增观看计划默认暂停，候选 ' +
                  plan.automation.plans.length.toString() + ' 项。'),
              if (plan.automation.tagRules > 0)
                const Text('标签开播规则按名称合并，新增规则默认暂停。启用后会跟随本机同名标签下的关注变动。'),
              if (previous != null && previous.protectedCount + previous.unknown > 0)
                AstraText('原库保留 {secrets} 条加密记录和 {settings} 项旧配置。请重新登录。',
                    args:{'secrets':previous.protectedCount,'settings':previous.unknown}),
              if (serverCount>0)
                StatefulBuilder(builder:(_,refresh) => CheckboxListTile(
                  contentPadding:EdgeInsets.zero,title:Text(ClientWords.of(ctx,
                    '导入 {count} 个 WebDAV 服务器地址',args:{'count':serverCount})),
                  subtitle:const AstraText('只导入地址和名称，稍后手动填写登录信息'),
                  value:withServers,onChanged:(v) => refresh(() => withServers = v == true),
                )),
              if (activity.hasWall())
                StatefulBuilder(builder:(_,refresh)=>_WallLayoutChoice(withLayout,
                  canLayout?(v)=>refresh(()=>withLayout=v):null,restore:activity)),
              if (activity.hasWall(tv:true))
                StatefulBuilder(builder:(_,refresh)=>_WallLayoutChoice(withTvLayout,
                  canTvLayout?(v)=>refresh(()=>withTvLayout=v):null,restore:activity,tv:true)),
              if (tv!=null && !tv.empty)
                StatefulBuilder(builder:(_,refresh)=>_TvRestoreChoice(
                  tv,known,withTv,(v)=>refresh(()=>withTv=v),only:televisionOnly,renamed:renamed)),
              if (replacement!=null)
                Text('也可单独替换本机 '+replacement.playlists.length.toString()+' 个自建列表。'
                    '原列表中的本地节目单需要重新导入。'),
              if (tv!=null && tv.empty && tv.skipped>0)
                const Text('网络电视分组无有效记录或超过容量上限，已跳过。'),
              for (final row in video.counts.entries)
                StatefulBuilder(builder:(_,refresh)=>CheckboxListTile(
                  value:videoParts.contains(row.key),contentPadding:EdgeInsets.zero,
                  title:Text(switch(row.key) {
                    VideoImportPart.replays=>ClientWords.of(ctx,'合并直播回放进度 · {count} 条',args:{'count':row.value}),
                    VideoImportPart.douyuHistory=>ClientWords.of(ctx,'合并斗鱼回看记录 · {count} 条',args:{'count':row.value}),
                    VideoImportPart.progress=>'合并视频观看进度 · '+row.value.toString()+' 条',
                    VideoImportPart.search=>'补充视频搜索记录 · '+row.value.toString()+' 条',
                    VideoImportPart.preferences=>'恢复视频播放器偏好 · '+row.value.toString()+' 项',
                  }),
                  subtitle:Text(switch(row.key) {
                    VideoImportPart.replays=>ClientWords.of(ctx,'仅补充缺失的回放编号和进度，保留本机记录。'),
                    VideoImportPart.douyuHistory=>ClientWords.of(ctx,'仅在本机补充标题、作者和观看时间，包含已看完的视频。'),
                    VideoImportPart.progress=>'保留本机进度。续播时核对分集和时间。',
                    VideoImportPart.search=>'已有关键词优先，最多保留 20 条。',
                    VideoImportPart.preferences=>'只填补未设置的画质、字幕、视频弹幕和自动连播选项。',
                  }),onChanged:(v)=>refresh((){
                    if (v==true) {videoParts.add(row.key);} else {videoParts.remove(row.key);}
                  }))),
              if (video.skipped>0) Text('已略过无效或超限的视频资料 '+video.skipped.toString()+' 项'),
              if (music!=null && music.changed)
                StatefulBuilder(builder:(_,refresh)=>CheckboxListTile(
                  contentPadding:EdgeInsets.zero,value:withMusic,
                  title:Text('合并音乐资料 · 新增 '+music.tracks.toString()+' 首'),
                  subtitle:Text([
                    music.lists.toString()+' 个歌单、'+music.albums.toString()+' 张收藏专辑、'+music.artists.toString()+' 位歌手、'+
                      music.likes.toString()+' 首喜欢、'+music.recent.toString()+' 条最近播放。',
                    '同名歌单保留本机顺序并追加新曲目。仅导入歌曲资料，不含音频和账号。',
                    if (music.queue) '本机队列为空，将恢复旧版队列。'
                    else if (plan.music.queue.isNotEmpty) '保留本机队列，旧版不同的队列另存为歌单。',
                  ].join('\n')),onChanged:(v)=>refresh(()=>withMusic=v==true)))
              else if (!plan.music.empty)
                Text(music==null?'本机音乐资料格式或容量不匹配，已保留原库。':'音乐资料均已存在。'),
              if ((music?.skipped??plan.music.skipped)>0)
                Text('已跳过 '+(music?.skipped??plan.music.skipped).toString()+' 条无效、超限或重复的音乐记录。'),
              if(importCount>0)
                StatefulBuilder(builder:(_,refresh)=>CheckboxListTile(
                  contentPadding:EdgeInsets.zero,
                  title:Text('合并 '+importCount.toString()+' 个录制任务'),
                  subtitle:const Text('保留画质与弹幕偏好，导入后暂停。旧文件留在原位置。'),
                  value:withRecordings,onChanged:(v)=>refresh(()=>withRecordings=v==true))),
              if(plan.recording.skipped>0)
                Text('已跳过 '+plan.recording.skipped.toString()+' 条无效或仅本机可用的录制记录'),
              if (plan.interactions.isNotEmpty)
                StatefulBuilder(builder:(_,refresh)=>_InteractionBackupChoice(withInteractions,
                  review.addedInteractions==0?null:(v)=>refresh(()=>withInteractions=v),
                  restoreCount:review.addedInteractions,removed:review.displacedInteractions)),
              if (plan.observations.isNotEmpty)
                StatefulBuilder(builder:(_,refresh) => CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title:Text(review.addedObservations==0?'本地观看事件没有新增内容':
                      '导入 ${review.addedObservations} 条本地观看事件'),
                  subtitle:Text(review.addedObservations==0?'重复或超出保留范围的事件已跳过。':
                      review.displacedObservations>0
                          ?'仅保留最近 10,000 条，将移除本机最早的 ${review.displacedObservations} 条事件。'
                          :'只保存在本机，不会开启后续记录'),
                  value:withLocalEvents,
                  onChanged:review.addedObservations==0?null:(v) => refresh(() => withLocalEvents = v == true),
                )),
            ])),
            actions: [
              TextButton(
                onPressed: () => decide(c),
                child: const AstraText('取消'),
              ),
              if (!replaceSelected && !televisionOnly && tv!=null && !tv.empty)
                TextButton(onPressed:()=>decide(c,justTv:true),child:const AstraText('仅恢复网络电视')),
              if (replacement!=null)
                TextButton(style:TextButton.styleFrom(foregroundColor:Theme.of(c).colorScheme.error),
                  onPressed:()=>decide(c,overwriteTv:true),child:const AstraText('替换自建列表')),
              if (!replaceSelected && plan.hasFollows && plan.hasOtherData)
                TextButton(
                  onPressed:()=>decide(c,justFollows:true),
                  child:const AstraText('仅恢复关注与分区'),
                ),
              if (!replaceSelected && incoming.isNotEmpty && review.sameIdConflicts==0 &&
                  !plan.incomplete.contains(DataPart.follows))
                TextButton(
                  style:TextButton.styleFrom(foregroundColor:Theme.of(c).colorScheme.error),
                  onPressed: () => decide(c,followReplacement:true),
                  child: const AstraText('替换关注'),
                ),
              FilledButton(
                style:replaceSelected?FilledButton.styleFrom(
                    backgroundColor:Theme.of(c).colorScheme.error,
                    foregroundColor:Theme.of(c).colorScheme.onError):null,
                autofocus:TelevisionSettings.active(ctx) && !replaceSelected,
                onPressed: blockedReplacement?null:() => decide(c,followReplacement:false),
                child: AstraText(replaceSelected?'继续替换':
                    review.displacedInteractions>0 || review.displacedObservations>0
                        ?'导入':'合并并保留本机资料'),
              ),
            ],
          ),
        );
        if (!ctx.mounted || valid?.call()==false) return false;
        final choice=selection;
        if (choice!=null) {
          plan=full.selecting(choice.parts);
          replaceSelected=choice.replace;
          continue;
        }
        if (replaceTv && replacement!=null && tv!=null) {
          String totals(String from,int lists,int channels)=>label(from)+' · '+
              label('自建列表')+' '+lists.toString()+' / '+label('频道数')+' '+channels.toString();
          if (!await confirm(ctx,label('替换自建列表'),[
            totals('本机',replacement.playlists.length,replacement.channels),
            totals('备份',tv.playlists,tv.channels),
            ClientWords.of(ctx,'将移除本机独有的频道配置和 {guides} 份专属节目单。内置列表、收藏、历史和独立节目源保留。',
                args:{'guides':replacement.localGuides}),
          ].join('\n'),replacing:true,routes:routes)) return false;
          if (!ctx.mounted || valid?.call()==false) return false;
          store.replaceTvPlaylists(tv,replacement);
          return finish('已替换自建列表，新增订阅默认暂停同步',[
            ()=>guide.restored(replaced:replacement.playlists),
          ]);
        }
        if (restrictTv) return await preview(ctx,plan.televisionOnly(),valid:valid,routes:routes,televisionOnly:true);
        if (restrict) return await preview(ctx,plan.followsOnly(),valid:valid,routes:routes,original:full);
        if (replace==null) return false;
        if (videoParts.isEmpty && !hasActivity() && plan.automation.empty && !withRecordings && !withMusic && !withServers &&
            !withTv && !withInteractions && !withLocalEvents && plan.favorites.isEmpty && plan.history.isEmpty &&
            plan.notes.isEmpty && plan.groups.isEmpty && plan.visits.isEmpty && plan.tags.isEmpty && plan.settings.isEmpty) {
          notice(ctx,ClientWords.of(ctx,'未选择要导入的记录'));
          return false;
        }
        if (replaceSelected && !await confirm(ctx,label('替换所选内容'),[
          labels,
          label('替换将删除所选分组中仅本机有的记录。其他分组不变，另选的设备资料仅合并。'),
          if (retained.isNotEmpty) retained,
          if (counts.containsKey(DataPart.follows)) ...alertChanges,
        ].join('\n'),replacing:true,routes:routes)) return false;
        if (replace &&
            !await confirm(
              ctx,
              label('替换关注'),
              [
                ClientWords.of(ctx,'将删除本机独有的 {lost} 个关注，保留备份中的 {count} 个。其他内容合并，本地视频与网络电视不受影响。',
                    args:{'lost':lost,'count':incoming.length}),
                ...alertChanges,
              ].join('\n'),
              replacing:true,routes:routes,
            ))
          return false;
        if (!ctx.mounted || valid?.call() == false) return false;
        if (replace) {
          final latest=platformIds(store.favorites);
          if (latest.length!=device.length || !latest.containsAll(device)) {
            notice(ctx,label('本机资料已变化，请重新预览。'));
            return false;
          }
        }
        final hasAgenda=plan.automation.plans.isNotEmpty;
        final generation=hasAgenda?store.preference('watchAgendaGeneration'):null;
        final added = store.merge(plan, replaceFollows:replace,withLocalEvents:withLocalEvents,
          withInteractions:withInteractions,withTv:withTv,withServers:withServers,
          withSearch:withSearch,withSearchScope:withSearchScope,withLayout:withLayout,withTvLayout:withTvLayout,
          reviewed:review,replaceNotes:picks.notes,joinGroups:picks.links,growHistory:picks.grow,
          replaceSelected:replaceSelected,
          video:video,videoParts:videoParts,music:withMusic?music:null,
          recordSources:withRecordings?sources:const <String>{});
        return finish(added?'导入完成':'没有新增内容',[
          if (added && withTv) ()=>guide.restored(channels:(tv?.playlists??0)>0),
          if (added && withRecordings) recorder.attachImported,
          if (added && hasAgenda) () {
            if (generation!=store.preference('watchAgendaGeneration')) agenda.reload();
          },
        ],skipped:replaceSelected || picks.grow?0:review.omitted);
      }
    } on TransferChanged {
      if (ctx.mounted) notice(ctx,ClientWords.of(ctx,'本机资料已变化，请重新预览。'));
      return false;
    } catch (_) {
      if (ctx.mounted) notice(ctx, '操作未完成，请核对文件内容和版本');
      return false;
    }
  }
}
