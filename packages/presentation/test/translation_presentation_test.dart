import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:astra_application/astra_application.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:astra_presentation/astra_presentation.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey, MethodCall, MethodChannel, SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

class _MemLibrary implements Library, InteractionJournal {
  @override
  List<InteractionRecord> records({RoomId? room, int limit = 2000}) => const [];

  final Map<String, Object?> _prefs = {};
  final List<Room> _favorites = [];
  final List<Room> _history = [];

  @override
  List<Room> get favorites => _favorites;

  @override
  List<Room> get history => _history;

  @override
  bool follows(RoomId id) => _favorites.any((r) => r.id == id);

  @override
  void clearHistory() => _history.clear();

  @override
  Object? preference(String key) => _prefs[key];

  @override
  void setPreference(String key, Object? value) {
    if (value == null) {
      _prefs.remove(key);
    } else {
      _prefs[key] = value;
    }
  }

  @override
  String note(RoomId id) => '';

  @override
  List<Room> related(RoomId id) => const [];

  @override
  void noSuchMethod(Invocation invocation) {}
}

class _CloseWindow implements DesktopHost {
  @override
  bool get playbackHidden => false;
  @override
  bool get systemFull => false;
  @override
  bool get pinned => false;
  @override
  Future<CloseChoice> Function(bool exiting)? confirm;
  @override
  bool get secondary => false;
  @override
  bool get miniature => false;
  @override
  bool get traySupported => true;
  @override
  bool get supportsMenuIcon => false;
  @override
  void noSuchMethod(Invocation invocation) {}
}

class _SessionWindow extends _CloseWindow implements DesktopSessionMonitor {
  @override
  bool? sessionLocked = false;
  @override
  bool playbackHidden = false;
  @override
  void Function()? sessionChanged;
}

class _AudioVisibility extends DefaultTranslationHost {
  _AudioVisibility(Library store) : super(store);
  bool locked = false, background = false;
  final transitions = <bool>[];
  @override
  void notifyScreenLocked(bool value) {
    locked = value;
    transitions.add(locked || background);
  }
  @override
  void notifyAppBackgrounded(bool value) {
    background = value;
    transitions.add(locked || background);
  }
}

class _FakeArchive implements ArchivePort {
  @override
  Future<List<CapturedFile>> list() async => const [];

  @override
  void noSuchMethod(Invocation invocation) {}
}

final class _FakeSource implements Source {
  const _FakeSource();
  @override
  String get id => 'direct';
  @override
  String get title => 'Direct';
  @override
  Set<Capability> get capabilities => const {Capability.playback};
  @override
  Room? recognize(String text) => null;
  @override
  Future<List<Room>> browse({String keyword = '', int page = 1}) async =>
      const [];
  @override
  Future<StreamInfo> resolve(Room room) async =>
      StreamInfo(room, [Line(Uri.parse('https://example.invalid/live.m3u8'))]);
}

final class _ReplaySource extends _FakeSource implements ReplayDirectory {
  const _ReplaySource();
  @override
  String get id => 'replay';
  @override
  Set<Capability> get capabilities => const {Capability.replay};
  @override
  Set<String> get sites => const {};
  @override
  Future<List<Room>> archives(Room room, int page) async => const [];
}

class _FakeDecoder implements Decoder, Timeline {
  @override
  Future<({Duration position, Duration length})> readPosition() async =>
      (position: Duration.zero, length: const Duration(minutes: 30));

  @override
  Future<void> seek(Duration target) async {}

  @override
  Future<void> rate(double value) async {}

  @override
  Future<void> open(Line line) async {}

  @override
  Future<void> get rendered => Future.value();

  @override
  Stream<Failure> get failures => const Stream.empty();

  @override
  Future<void> volume(double percent) async {}

  @override
  Future<void> pause(bool paused) async {}

  @override
  Future<void> close() async {}
}

class _OpeningDecoder extends _FakeDecoder {
  final frame = Completer<void>();
  final levels = <double>[];
  final pauses = <bool>[];

  @override
  Future<void> get rendered => frame.future;
  @override
  Future<void> volume(double percent) async => levels.add(percent);
  @override
  Future<void> pause(bool paused) async => pauses.add(paused);
}

class _SubtitleFakeDecoder extends _FakeDecoder
    implements SubtitleDecoderBridge {
  final List<bool> visibleCalls = [];
  final List<String?> selectedTrackCalls = [];
  final StreamController<SubtitleCueEvent> _cues =
      StreamController<SubtitleCueEvent>.broadcast();
  final StreamController<List<SubtitleTrackInfo>> _tracks =
      StreamController<List<SubtitleTrackInfo>>.broadcast();

  @override
  Future<List<SubtitleTrackInfo>> listSubtitleTracks() async => const [
    SubtitleTrackInfo(
      id: 'sub-1',
      title: 'Built-in',
      language: 'en',
      isSelected: true,
    ),
  ];

  @override
  Future<bool> selectSubtitleTrack(String? trackId) async {
    selectedTrackCalls.add(trackId);
    return true;
  }

  @override
  Future<bool> setNativeSubtitleVisible(bool visible) async {
    visibleCalls.add(visible);
    return true;
  }

  @override
  void updateSubtitleEpoch(TranslationEpoch epoch) {}

  @override
  Stream<SubtitleCueEvent> get subtitleCues => _cues.stream;

  @override
  Stream<List<SubtitleTrackInfo>> get subtitleTracks => _tracks.stream;

  @override
  Future<void> close() async {
    await _cues.close();
    await _tracks.close();
  }
}

class _FakeFonts implements LocalFonts {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
  @override
  Map<String, String> get choices => const {};

  @override
  String? selected(bool overlay) => null;

  @override
  Future<({String key, bool existing})?> importFile() async => null;

  @override
  Future<void> apply(String? key, bool overlay) async {}

  @override
  Future<void> remove(String key) async {}
}

class _FakeCovers implements Covers {
  @override
  void noSuchMethod(Invocation invocation) {}
}

class _FakeWindow implements PlaybackWindow {
  @override
  bool get canFloat => false;

  @override
  Stream<WindowMode> get modes => const Stream.empty();

  @override
  void active(
    Object owner, {
    required bool on,
    required bool awake,
    required bool auto,
  }) {}

  @override
  Future<bool> enter() async => false;
}

class _FakeBackups implements ForegroundBackup {
  @override
  void noSuchMethod(Invocation invocation) {}
}

class _FakeGuide implements Guide {
  @override
  List<Room> get channels => const [];

  @override
  void noSuchMethod(Invocation invocation) {}
}

class _FakeReleaseStorage implements ReleaseStorage {
  @override
  String get label => '默认目录';
  @override
  bool get custom => false;
  @override
  bool get systemPicker => false;
  @override
  Future<bool> needsChoice() async => false;
  @override
  Future<bool> choose({required bool useDefault}) async => true;
}

class _FakeReleases implements ReleaseChannel {
  @override
  ReleaseStorage get storage => _FakeReleaseStorage();

  @override
  void noSuchMethod(Invocation invocation) {}
}

class _FakeWallpapers implements WallpaperShelf {
  _FakeWallpapers(this.scene);
  final WallpaperScene? scene;
  @override
  WallpaperScene? current() => scene;

  @override
  void noSuchMethod(Invocation invocation) {}
}

Services _buildTestServices(
  Library store, {
  WallpaperScene? background,
  TranslationHost? translation,
  LiveChat? chat,
  Decoder Function()? decoder,
  DesktopHost? desktop,
  bool recordingOwner = false,
  ReleaseChannel? releases,
  bool television = false,
  String operatingSystem = '',
}) {
  final catalog = Catalog(const [_FakeSource(), _ReplaySource()]);
  return Services(
    catalog: catalog,
    chat: {if (chat != null) 'direct': chat},
    localDevices: (_,_) async => false,
    extractLinks: (_) => const [],
    readFollowFile: () async => null,
    saveFollowFile: (_) async => false,
    saveFrame: (_) async => false,
    activeFont: (_) => null,
    fonts: _FakeFonts(),
    accent: () async => null,
    agenda: WatchAgenda(store, catalog),
    backups: _FakeBackups(),
    receivers: () => const Stream.empty(),
    control: MediaControls(),
    showRemote: (_) async {},
    covers: _FakeCovers(),
    window: _FakeWindow(),
    library: store,
    guide: _FakeGuide(),
    player: decoder ?? () => _FakeDecoder(),
    discardStandby: () {},
    recorder: Recorder(catalog, store, _FakeArchive(), const {}, owner: recordingOwner),
    desktop: desktop,
    exportFile: (_) async => null,
    exportJournal: () async => false,
    saveInteractions: (_) async => false,
    display: (_, _) => const ColoredBox(color: Colors.black),
    openFile: () async => null,
    manageTv: (_) async {},
    manageAccounts: (_) async {},
    transfer: (_) async {},
    accountSites: const {},
    manageSite: (_, _) async {},
    transferItem: (_, _) async {},
    releases: releases ?? _FakeReleases(),
    checkEndpoint: (_) async {},
    saveDiagnostic: (_) async => false,
    reportQr: (_, {bool favorites = false}) async =>
        (image: const SizedBox.shrink(), stop: () {}),
    wallpapers: _FakeWallpapers(background),
    receiveText: (_) async => null,
    translation: translation,
    television: television,
    operatingSystem: operatingSystem,
  );
}

class _TvUpdates extends _FakeReleases implements ReleaseStorage {
  final pending = <Completer<void>>[];
  int launched = 0;

  @override
  Future<String?> open(ReleaseAsset asset, {required bool Function() stillRequested}) async {
    final verified = Completer<void>();
    pending.add(verified);
    await verified.future;
    if (stillRequested()) launched++;
    return null;
  }

  final finish = Completer<void>();
  final asset = ReleaseAsset('PureLive-6.3.0-16300-android-armeabi-v7a-release.apk',
      Uri.parse('https://example.org/sample.apk'), 100, 'a' * 64, PackageAction.android);

  @override
  ReleaseStorage get storage => this;
  @override
  String get label => '应用默认目录';
  @override
  bool get custom => false;
  @override
  bool get systemPicker => true;
  @override
  Future<bool> needsChoice() async => true;
  @override
  Future<bool> choose({required bool useDefault}) async => useDefault;
  @override
  Future<ReleaseSnapshot> check() async => ReleaseSnapshot(
      const ReleaseNumber(5, 4, 25, 5129),
      PublishedRelease(const ReleaseNumber(6, 3, 0, 16300), asset.uri, '说明', assets: [asset]));
  @override
  Future<void> download(ReleaseAsset file, void Function(int) progress) async {
    progress(15);
    await finish.future;
    progress(file.bytes);
  }

  @override
  Future<List<PublishedRelease>> history({bool refresh = false}) async => [
    for (var i = 25; i >= 20; i--)
      PublishedRelease(ReleaseNumber(5, 4, i, 5100 + i), asset.uri, '长更新说明' * 80,
          date: '2026-12-21', resources: [ReleaseResource(asset.name, asset.uri)]),
  ];
}

Future<_TvUpdates> _openUpdates(WidgetTester t, String route, Size size, {double scale = 1}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.reset);
  final store = _MemLibrary()
    ..setPreference('language', 'zh')
    ..setPreference('enableAutoCheckUpdate', false)
    ..setPreference('textScaleFactor', scale);
  final updates = _TvUpdates();
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await t.pumpWidget(PureClient(_buildTestServices(store,
      television: true, operatingSystem: 'android', releases: updates)));
  await t.pumpAndSettle();
  unawaited(t.state<NavigatorState>(find.byType(Navigator).first).pushNamed<void>(route));
  await t.pumpAndSettle();
  return updates;
}

class _RetryChat implements LiveChat {
  int starts = 0;
  final connected = StreamController<ChatEvent>();

  @override
  Stream<ChatEvent> listen(RoomId id) {
    if (++starts == 1) {
      return Stream.error(const Failure(Problem.transport, '弹幕连接超时'));
    }
    connected.add(const ChatEvent(ChatKind.connected, '已连接'));
    return connected.stream;
  }
}

void main() {
  testWidgets('mirror holds late first frames until both the call and window allow playback', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1280, 720);
    addTearDown(t.view.reset);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final decoder = _OpeningDecoder();
    final store = _MemLibrary()..setPreference('language', 'zh');
    final window = _SessionWindow();
    final services = _buildTestServices(store, operatingSystem: 'windows',
        desktop: window, decoder: () => decoder);
    await t.pumpWidget(PureClient(services));
    await t.pumpAndSettle();
    final dynamic client = t.state(find.byType(PureClient));
    final live = Room(RoomId('direct', 'demo'), name: 'Host', title: 'Live', status: Broadcast.live);
    unawaited(client.open(live) as Future<void>);
    for (var i = 0; i < 30 && decoder.levels.isEmpty; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    final WatchSession session = client.playback.currentState.session;
    expect(session.stage, Stage.buffering);
    final resume = await services.control.suspendForMirror!();
    await t.pump();
    expect(decoder.levels.last, 0);
    decoder.frame.complete();
    await t.pumpAndSettle();
    expect(session.stage, Stage.paused);
    expect(decoder.pauses, [true]);
    session.setWindowPaused(true);
    await resume!();
    await t.pump();
    expect(session.stage, Stage.paused);
    expect(decoder.levels.last, 0);
    session.setWindowPaused(false);
    await t.pumpAndSettle();
    expect(session.stage, Stage.playing);
    expect(decoder.levels.last, greaterThan(0));
    expect(decoder.pauses, [true, false]);

    final unfocused = await services.control.suspendForMirror!();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await unfocused!();
    await t.pumpAndSettle();
    expect(session.stage, Stage.playing);
    expect(decoder.levels.last, greaterThan(0));

    final locked = await services.control.suspendForMirror!();
    window.sessionLocked = true;
    window.sessionChanged!();
    await locked!();
    await t.pump();
    expect(session.stage, Stage.paused);
    window.playbackHidden = true;
    window.sessionLocked = false;
    window.sessionChanged!();
    await t.pump();
    expect(session.stage, Stage.paused);
    window.playbackHidden = false;
    window.sessionChanged!();
    await t.pumpAndSettle();
    expect(session.stage, Stage.playing);

    final unknown = await services.control.suspendForMirror!();
    window.sessionLocked = null;
    await unknown!();
    await t.pump();
    expect(session.stage, Stage.paused);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(session.stage, Stage.playing);
    decoder.pauses.clear();

    // A user pause takes precedence, even after a second incoming session.
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.pumpAndSettle();
    expect(session.stage, Stage.paused);
    final next = await services.control.suspendForMirror!();
    await resume();
    await next?.call();
    await t.pumpAndSettle();
    expect(session.stage, Stage.paused);
    expect(decoder.pauses, [true]);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('speech follows desktop privacy and visibility independently of focus', (t) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final store = _MemLibrary()..setPreference('language', 'zh');
    final window = _SessionWindow();
    final audio = _AudioVisibility(store);
    final services = _buildTestServices(store, operatingSystem: 'windows',
        desktop: window, translation: audio);
    await t.pumpWidget(PureClient(services));
    await t.pumpAndSettle();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(audio.transitions, isNotEmpty);
    expect(audio.transitions, everyElement(false));
    window.sessionLocked = true;
    window.sessionChanged!();
    expect(audio.locked, isTrue);
    audio.transitions.clear();
    window.playbackHidden = true;
    window.sessionLocked = false;
    window.sessionChanged!();
    expect(audio.transitions, everyElement(true));
    expect(audio.background, isTrue);
    window.playbackHidden = false;
    window.sessionChanged!();
    expect(audio.transitions.last, isFalse);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    expect(audio.background, isTrue);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(audio.background, isFalse);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    window.sessionLocked = null;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(audio.locked, isTrue);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(audio.locked, isFalse);
    await t.pumpWidget(const SizedBox.shrink());
    expect(window.sessionChanged, isNull);
  });

  testWidgets('late mirror disconnect cannot restart another room after focus returns', (t) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final store = _MemLibrary()..setPreference('language', 'zh');
    final services = _buildTestServices(store, operatingSystem: 'windows', desktop: _CloseWindow());
    await t.pumpWidget(PureClient(services));
    await t.pumpAndSettle();
    final dynamic client = t.state(find.byType(PureClient));
    Room live(String id) => Room(RoomId('direct', id), name: id, title: id, status: Broadcast.live);
    unawaited(client.open(live('A')) as Future<void>);
    await t.pumpAndSettle();
    final dynamic player = client.playback.currentState;
    final WatchSession session = player.session;
    final first = await services.control.suspendForMirror!();
    expect(session.stage, Stage.paused);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await first!();
    await t.pump();
    expect(session.stage, Stage.paused);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(session.stage, Stage.playing);

    final old = await services.control.suspendForMirror!();
    await player.switchTo(live('B'));
    await t.pumpAndSettle();
    expect(session.room?.id.value, 'B');
    expect(session.stage, Stage.playing);
    final current = await services.control.suspendForMirror!();
    await old!();
    await t.pump();
    expect(session.stage, Stage.paused);
    await current!();
    await t.pumpAndSettle();
    expect(session.stage, Stage.playing);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('fullscreen replay releases a parked mouse after a keyboard shortcut', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1280, 720);
    addTearDown(t.view.reset);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final store = _MemLibrary()..setPreference('language', 'zh');
    final services = _buildTestServices(store, operatingSystem: 'windows',
        desktop: _CloseWindow());
    await t.pumpWidget(PureClient(services));
    await t.pumpAndSettle();
    final dynamic client = t.state(find.byType(PureClient));
    final room = Room(RoomId('direct', 'demo'), name: 'Host', title: 'Test',
        link: Uri.https('example.invalid', '/video.mp4'), status: Broadcast.replay);
    unawaited(client.open(room) as Future<void>);
    await t.pumpAndSettle();
    final dynamic player = client.playback.currentState;
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(40, 110));
    addTearDown(mouse.removePointer);
    // Opening the wide view also exercises the adjustable chat divider.
    expect(find.bySemanticsLabel('聊天区宽度'), findsOneWidget);
    await mouse.moveTo(t.getCenter(find.byType(Slider).first));
    await t.pump(const Duration(seconds: 5));
    expect(player.controls, isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.keyF);
    await t.pumpAndSettle();
    expect(player.full, isTrue);
    final track = t.getCenter(find.byType(Slider).first);
    await mouse.moveTo(track);
    await t.pump();
    expect(player.timeline.currentState.hovering, isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.pumpAndSettle();
    expect(player.session.stage, Stage.paused);
    await t.pump(const Duration(seconds: 5));
    expect(player.controls, isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.pumpAndSettle();
    expect(player.session.stage, Stage.playing);
    await t.pump(const Duration(seconds: 5));
    await t.pump();
    expect(player.controls, isFalse);
    expect(player.timeline.currentState.hovering, isFalse);
    await mouse.moveTo(track + const Offset(2, -2));
    await t.pump();
    expect(player.controls, isTrue);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpAndSettle();
  });

  testWidgets('narrow chat keeps the timeout and retries without restarting video', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 700);
    addTearDown(t.view.reset);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final chat = _RetryChat();
    addTearDown(chat.connected.close);
    final store = _MemLibrary()
      ..setPreference('language', 'en')
      ..setPreference('textScaleFactor', 1.5)
      ..setPreference('danmakuConnectionManaged', true)
      ..setPreference('danmakuConnectionRetryEnabled', true);
    await t.runAsync(() async {
      await t.pumpWidget(PureClient(_buildTestServices(store, operatingSystem: 'android', chat: chat)));
      for (int i = 0; i < 120 && find.byType(Navigator).evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 16));
        await t.pump();
      }
    });
    await t.pumpAndSettle();
    final dynamic client = t.state(find.byType(PureClient));
    final room = Room(RoomId('direct', 'demo'), name: 'Host', title: 'Test', status: Broadcast.live);
    unawaited(client.open(room) as Future<void>);
    await t.pumpAndSettle();
    final dynamic player = client.playback.currentState;
    final decoder = player.session.active;
    expect(decoder, isNotNull);
    expect(find.text('Chat connection timed out'), findsOneWidget);
    expect(find.textContaining('Chat reconnects in '), findsOneWidget);
    await t.tap(find.byTooltip('Reconnect now'));
    await t.pumpAndSettle();
    expect(chat.starts, 2);
    expect(player.conversation.state, ChatStatus.active);
    expect(player.session.active, same(decoder));
    expect(player.session.stage, Stage.playing);
    expect(find.byTooltip('Reconnect now'), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpAndSettle();
  });

  Future<void> press(WidgetTester t, LogicalKeyboardKey key, [int count = 1]) async {
    for (var i = 0; i < count; i++) {
      await t.sendKeyEvent(key);
      await t.pumpAndSettle();
    }
  }

  for (final mode in ['wallpaper', 'quiet', 'player']) {
    testWidgets('Android predictive back cancels and commits once on $mode', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(400, 820);
      addTearDown(t.view.reset);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final store = _MemLibrary()
        ..setPreference('language', 'zh')
        ..setPreference('reduceMotion', mode == 'quiet');
      final services = _buildTestServices(store, operatingSystem: 'android',
          background: mode == 'wallpaper' ? const WallpaperScene('color', 'marine') : null);
      await t.pumpWidget(PureClient(services));
      await t.pumpAndSettle();
      final nav = t.state<NavigatorState>(find.byType(Navigator).first);
      final dynamic client = t.state(find.byType(PureClient));
      var returns = 0;
      final allowed = ValueNotifier(mode != 'wallpaper');
      addTearDown(allowed.dispose);
      if (mode == 'player') {
        final room = Room(RoomId('direct', 'demo'), name: 'Host', title: 'Test', status: Broadcast.live);
        unawaited((client.open(room) as Future<void>).then((_) { returns++; }));
      } else {
        unawaited(nav.push(MaterialPageRoute<void>(
          builder: (_) => ValueListenableBuilder<bool>(
            valueListenable: allowed,
            builder: (_, canPop, child) => PopScope(canPop: canPop, child: child!),
            child: const Scaffold(body: Text('Details')),
          ),
        )).then((_) { returns++; }));
      }
      Future<void> paint() async {
        for (var i = 0; i < 8; i++) {
          await t.pump(const Duration(milliseconds: 90));
        }
      }
      Future<void> gesture(String action, [double progress = 0]) async {
        const channel = SystemChannels.backGesture;
        final data = channel.codec.encodeMethodCall(MethodCall(action, {
          'touchOffset': [5.0 + progress * 180, 300.0], 'progress': progress, 'swipeEdge': 0,
        }));
        await t.binding.defaultBinaryMessenger.handlePlatformMessage(channel.name, data, (_) {});
        await t.pump();
      }
      await paint();
      if (!allowed.value) {
        await gesture('startBackGesture');
        expect(nav.userGestureInProgress, isFalse);
        await gesture('commitBackGesture');
        await paint();
        expect(returns, 0);
        allowed.value = true;
        await t.pump();
      }
      expect(nav.canPop(), isTrue);
      await gesture('startBackGesture');
      await gesture('updateBackGestureProgress', .45);
      expect(nav.userGestureInProgress, isTrue);
      await gesture('cancelBackGesture');
      await paint();
      expect(nav.userGestureInProgress, isFalse);
      expect(returns, 0);
      expect(nav.canPop(), isTrue);
      await gesture('startBackGesture');
      await gesture('updateBackGestureProgress', .65);
      await gesture('commitBackGesture');
      await paint();
      expect(returns, 1);
      expect(nav.canPop(), isFalse);
      expect(nav.userGestureInProgress, isFalse);
      await t.pumpWidget(const SizedBox.shrink());
      await paint();
    });
  }

  testWidgets('update sheets translate the current folder and clear Android navigation', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(397, 794);
    t.view.padding = const FakeViewPadding(top: 75, bottom: 48);
    t.view.viewPadding = const FakeViewPadding(top: 75, bottom: 48);
    addTearDown(t.view.reset);
    final store = _MemLibrary()
      ..setPreference('language', 'en')
      ..setPreference('enableAutoCheckUpdate', false);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.runAsync(() async {
      await t.pumpWidget(PureClient(_buildTestServices(store,
          operatingSystem: 'android', releases: _TvUpdates())));
      for (var i = 0; i < 120 && find.byType(Navigator).evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 16));
        await t.pump();
      }
    });
    await t.pumpAndSettle();
    unawaited(t.state<NavigatorState>(find.byType(Navigator).first).pushNamed<void>('/version_page'));
    await t.pumpAndSettle();
    final transfer = find.byKey(const ValueKey('release-download'));
    await t.ensureVisible(transfer);
    await t.pumpAndSettle();
    await t.tap(transfer);
    await t.pumpAndSettle();
    void checkSheet() {
      final cancel = find.widgetWithText(TextButton, 'Cancel');
      expect(t.getRect(cancel).bottom, lessThanOrEqualTo(746));
    }
    checkSheet();
    expect(find.text('Download source · GitHub'), findsOneWidget);
    await t.tap(find.text('Download and verify in the app'));
    await t.pumpAndSettle();
    checkSheet();
    expect(find.textContaining('Current folder: Default app folder'), findsOneWidget);
    await t.tap(find.widgetWithText(TextButton, 'Cancel'));
    await t.pumpAndSettle();
    expect(transfer, findsOneWidget);
  });

  testWidgets('TV update keeps a moved focus fully visible when download actions appear', (t) async {
    final updates = await _openUpdates(t, '/version_page', const Size(640, 360), scale: 1.5);
    await press(t, LogicalKeyboardKey.arrowDown, 3);
    await press(t, LogicalKeyboardKey.enter);
    expect(Focus.of(t.element(find.text('在应用内下载并校验'))).hasFocus, isTrue);
    await press(t, LogicalKeyboardKey.enter);
    expect(Focus.of(t.element(find.text('每次选择副本位置'))).hasFocus, isTrue);
    await press(t, LogicalKeyboardKey.arrowLeft);
    await press(t, LogicalKeyboardKey.enter);
    await press(t, LogicalKeyboardKey.arrowDown);
    final directory = find.text('下载目录');
    expect(Focus.of(t.element(directory)).hasFocus, isTrue);
    updates.finish.complete();
    await t.pumpAndSettle();
    expect(find.text('打开系统安装器'), findsOneWidget);
    expect(Focus.of(t.element(directory)).hasFocus, isTrue);
    final row = find.ancestor(of: directory, matching: find.byType(InkWell)).first;
    expect(t.getRect(row).bottom, lessThanOrEqualTo(360));
  });

  testWidgets('leaving an update during verification revokes that tap but permits retry', (t) async {
    final updates = await _openUpdates(t, '/version_page', const Size(960, 540));
    updates.finish.complete();
    await press(t, LogicalKeyboardKey.arrowDown, 3);
    await press(t, LogicalKeyboardKey.enter, 2);
    await press(t, LogicalKeyboardKey.arrowLeft);
    await press(t, LogicalKeyboardKey.enter);
    final install = find.text('打开系统安装器');
    Future<void> start() async {
      await t.ensureVisible(install);
      await t.tap(install);
      await t.pumpAndSettle();
      expect(updates.pending.last.isCompleted, isFalse);
    }
    Future<void> finish(int expected) async {
      updates.pending.last.complete();
      await t.pumpAndSettle();
      expect(updates.launched, expected);
    }

    await start();
    final nav = t.state<NavigatorState>(find.byType(Navigator).first);
    unawaited(nav.pushNamed<void>('/version_history'));
    await t.pumpAndSettle();
    nav.pop();
    await t.pumpAndSettle();
    await finish(0);

    await start();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    await finish(0);

    await start();
    await finish(1);
    await start();
    nav.pop();
    await t.pumpAndSettle();
    await finish(1);
  });

  testWidgets('TV release details keep vertical traversal local and return to the chosen release', (t) async {
    await _openUpdates(t, '/version_history', const Size(960, 540));
    await press(t, LogicalKeyboardKey.arrowDown, 4);
    final selected = FocusManager.instance.primaryFocus!;
    await press(t, LogicalKeyboardKey.arrowRight);
    expect(Focus.of(t.element(find.text('更新说明'))).hasFocus, isTrue);
    final first = FocusManager.instance.primaryFocus;
    await press(t, LogicalKeyboardKey.arrowUp);
    expect(FocusManager.instance.primaryFocus, same(first));
    await press(t, LogicalKeyboardKey.arrowDown, 2);
    expect(Focus.of(t.element(find.text('打开 GitHub 发布页'))).hasFocus, isTrue);
    final last = FocusManager.instance.primaryFocus;
    await press(t, LogicalKeyboardKey.arrowDown);
    expect(FocusManager.instance.primaryFocus, same(last));
    await press(t, LogicalKeyboardKey.arrowLeft);
    expect(FocusManager.instance.primaryFocus, same(selected));
  });

  testWidgets('Large text TV card editor keeps hidden scroll choices local until save', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(640, 360);
    addTearDown(t.view.reset);
    final store = _MemLibrary()
      ..setPreference('language', 'en')
      ..setPreference('textScaleFactor', 1.5);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    // The real English catalogue is decoded outside the fake test clock.
    await t.runAsync(() async {
      await t.pumpWidget(PureClient(_buildTestServices(store, television: true, operatingSystem: 'android')));
      for (var frame = 0; frame < 120 && find.byType(Navigator).evaluate().isEmpty; frame++) {
        await Future<void>.delayed(const Duration(milliseconds: 16));
        await t.pump();
      }
    });
    await t.pumpAndSettle();
    final nav = t.state<NavigatorState>(find.byType(Navigator).first);
    unawaited(nav.pushNamed<void>('/settings'));
    await t.pumpAndSettle();

    Future<void> hit(String label) async {
      final target = find.text(label).last;
      await t.ensureVisible(target);
      await t.pumpAndSettle();
      await t.tap(target);
      await t.pumpAndSettle();
    }

    await hit('Room cards');
    await hit('Scroll overflowing text');
    await hit('Time live only');
    const hint = 'Scrolling is paused until the selected field is visible again.';
    expect(find.text(hint), findsOneWidget);
    await hit('Cancel');
    expect(store.preference('room_card_desktop_config'), isNull);

    await hit('Room cards');
    expect(find.text(hint), findsNothing);
    await hit('Show time on air');
    await hit('Save');
    expect((store.preference('room_card_desktop_config') as Map)['showLiveDuration'], isTrue);
    expect(store.preference('room_card_mobile_config'), isNull);
  });

  testWidgets('TV menu edits preserve disabled and other-mode slots from a backup', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(960, 540);
    addTearDown(t.view.reset);
    const saved = ['popular', 'multiview', 'videoMine', 'favorites', 'musicMine'];
    final store = _MemLibrary()
      ..setPreference('language', 'zh')
      ..setPreference('enableMultiView', false)
      ..setPreference('tvMenuOrder', saved)
      ..setPreference('tvMenuIcons', ['multiview:star', 'musicMine:moon']);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpWidget(PureClient(_buildTestServices(store, television: true, operatingSystem: 'android')));
    await t.pumpAndSettle();
    final nav = t.state<NavigatorState>(find.byType(Navigator).first);
    unawaited(nav.pushNamed<void>('/settings'));
    await t.pumpAndSettle();
    Future<void> press(LogicalKeyboardKey key) async {
      await t.sendKeyEvent(key);
      await t.pumpAndSettle();
    }

    final editor = find.text('导航显示');
    await t.ensureVisible(editor);
    await t.pumpAndSettle();
    await t.tap(editor);
    await t.pumpAndSettle();
    expect(find.text('编辑内容模式'), findsOneWidget);
    expect(find.text('多画面'), findsNothing);
    final item = find.text('热门');
    await t.tap(item);
    await t.pumpAndSettle();
    expect(store.preference('tvMenuHidden'), ['popular']);
    expect(store.preference('tvMenuOrder'), saved);
    await press(LogicalKeyboardKey.contextMenu);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.enter);
    final order = store.preference('tvMenuOrder') as List;
    expect(order.take(5), ['favorites', 'multiview', 'videoMine', 'popular', 'musicMine']);
    expect(order.toSet(), hasLength(order.length));
    expect(store.preference('tvMenuIcons'), ['multiview:star', 'musicMine:moon']);
  });

  testWidgets('TV settings stay in the action pane at its lower edge', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(960, 540);
    addTearDown(t.view.reset);
    final store = _MemLibrary()..setPreference('language', 'zh');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final services = _buildTestServices(store, television: true, operatingSystem: 'android');
    await t.pumpWidget(PureClient(services));
    await t.pumpAndSettle();
    final nav = t.state<NavigatorState>(find.byType(Navigator).first);
    unawaited(nav.pushNamed<void>('/settings'));
    await t.pumpAndSettle();
    Future<void> press(LogicalKeyboardKey key) async {
      await t.sendKeyEvent(key);
      await t.pumpAndSettle();
    }

    // The backup group has fewer actions than the rail has groups. The next
    // rail icon may be physically below the last action, across the gutter.
    for (var i = 0; i < 4; i++) {
      await press(LogicalKeyboardKey.arrowDown);
    }
    final group = FocusManager.instance.primaryFocus!;
    await press(LogicalKeyboardKey.arrowRight);
    for (var i = 0; i < 3; i++) {
      await press(LogicalKeyboardKey.arrowDown);
    }
    final last = FocusManager.instance.primaryFocus!;
    expect(last, isNot(same(group)));
    expect(Focus.of(t.element(find.text('导入与备份'))).hasFocus, isTrue);
    await press(LogicalKeyboardKey.arrowDown);
    expect(FocusManager.instance.primaryFocus, same(last));

    expect(await t.binding.handlePopRoute(), isTrue);
    await t.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus, same(group));
    await press(LogicalKeyboardKey.arrowRight);
    expect(FocusManager.instance.primaryFocus, same(last));
    await press(LogicalKeyboardKey.arrowLeft);
    expect(FocusManager.instance.primaryFocus, same(group));
    expect(await t.binding.handlePopRoute(), isTrue);
    await t.pumpAndSettle();
    expect(nav.canPop(), isFalse);
  });

  testWidgets('TV station list accepts a completed follow refresh without moving focus', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(960, 540);
    addTearDown(t.view.reset);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final store = _MemLibrary()..setPreference('language', 'zh');
    final services = _buildTestServices(store, television: true, operatingSystem: 'android');
    await t.pumpWidget(PureClient(services));
    await t.pumpAndSettle();
    final dynamic client = t.state(find.byType(PureClient));
    Room station(String key, String title) =>
        Room(RoomId('direct', key), name: key, title: title, status: Broadcast.live);
    final playing = station('active', 'Current');
    unawaited(client.open(playing) as Future<void>);
    Future<void> settle() async {
      for (var i = 0; i < 7; i++) {
        await t.pump(const Duration(milliseconds: 90));
      }
    }
    await settle();
    store.favorites.add(station('first', 'Before'));
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await settle();
    expect(find.text('Before'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pump();
    final focused = FocusManager.instance.primaryFocus;
    expect(focused?.debugLabel, '房间列表');
    store.favorites
      ..clear()
      ..add(station('new', 'New live room'))
      ..add(station('first', 'Updated'));
    unawaited(client.work.request(visible: false) as Future<void>);
    await settle();
    expect(find.text('New live room'), findsOneWidget);
    expect(find.text('Updated'), findsOneWidget);
    expect(find.text('Before'), findsNothing);
    expect(FocusManager.instance.primaryFocus, same(focused));
    await t.sendKeyEvent(LogicalKeyboardKey.select);
    await settle();
    expect(client.playback.currentState.room.id, RoomId('direct', 'first'));
    await t.pumpWidget(const SizedBox.shrink());
    await settle();
  });

  testWidgets('TV channel keys coalesce switches and drop stale direction input', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(960, 540);
    addTearDown(t.view.reset);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final store = _MemLibrary()..setPreference('language', 'zh');
    var opens = 0;
    final services = _buildTestServices(store, television: true, operatingSystem: 'android',
        decoder: () { opens++; return _FakeDecoder(); });
    await t.pumpWidget(PureClient(services));
    await t.pumpAndSettle();
    final dynamic client = t.state(find.byType(PureClient));
    final rooms = List.generate(10037, (i) => Room(RoomId('direct', 'r$i'),
        name: 'Host $i', title: 'Test', status: Broadcast.live,
        link: i == 0 ? Uri.https('example.invalid', '/video.mp4') : null));
    unawaited(client.open(rooms.last, origin: rooms) as Future<void>);
    Future<void> settle() async {
      for (var i = 0; i < 7; i++) {
        await t.pump(const Duration(milliseconds: 90));
      }
    }
    await settle();
    final dynamic player = client.playback.currentState;
    expect(player.room.id, rooms.last.id);
    expect(opens, 1);
    const down = LogicalKeyboardKey.channelDown;
    await t.sendKeyEvent(down);
    await t.pump(const Duration(milliseconds: 180));
    await t.sendKeyEvent(down);
    await t.pump(const Duration(milliseconds: 270));
    expect(opens, 1);
    await settle();
    expect(player.room.id, rooms[2].id);
    expect(opens, 2);

    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, '电视直播播放暂停');
    expect(await t.binding.handlePopRoute(), isTrue);
    await settle();
    expect(player.controls, isFalse);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await settle();
    expect(player.room.id, rooms[1].id);
    expect(find.text('2 / 10037'), findsOneWidget);
    await t.pump(const Duration(seconds: 3));
    expect(find.text('2 / 10037'), findsNothing);
    expect(player.controls, isFalse);
    var valid = true;
    expect(await services.control.perform!('up', null, () => valid), isTrue);
    valid = false;
    await settle();
    expect(player.room.id, rooms[1].id);
    expect(await services.control.perform!('up', null, () => true), isTrue);
    await settle();
    expect(player.room.id, rooms.last.id);
    expect(opens, 4);
    expect(find.text('10037 / 10037'), findsOneWidget);

    await t.sendKeyEvent(down);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await settle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, '房间列表');
    expect(find.text('10037 / 10037', skipOffstage: false), findsNothing);
    expect(await t.binding.handlePopRoute(), isTrue);
    await settle();
    expect(find.text('10037 / 10037'), findsNothing);
    await t.sendKeyEvent(down);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle();
    expect(player.room.id, rooms.last.id);
    expect(opens, 4);
    await t.sendKeyEvent(down);
    await t.pumpWidget(const SizedBox.shrink());
    await settle();
    expect(opens, 4);
  });

  for (final replay in [false, true]) {
    testWidgets('TV Back stays in the ${replay ? "replay" : "live"} player during toolbar focus changes', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(960, 540);
      addTearDown(t.view.reset);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final store = _MemLibrary()..setPreference('language', 'zh');
      final services = _buildTestServices(store, television: true, operatingSystem: 'android');
      await t.pumpWidget(PureClient(services));
      await t.pumpAndSettle();
      final nav = t.state<NavigatorState>(find.byType(Navigator).first);
      final dynamic client = t.state(find.byType(PureClient));
      final room = Room(RoomId('direct', 'demo'), name: 'Host', title: 'Test',
          link: replay ? Uri.https('example.invalid', '/video.mp4') : null,
          status: replay ? Broadcast.replay : Broadcast.live);
      var returned = false;
      unawaited((client.open(room) as Future<void>).then((_) { returned = true; }));
      Future<void> paint() async {
        for (var i = 0; i < 9; i++) {
          await t.pump(const Duration(milliseconds: 90));
        }
      }
      String? focus() => FocusManager.instance.primaryFocus?.debugLabel;
      const canvas = 'Player canvas';
      await paint();
      expect(focus(), canvas);

      // The button has focus, but the player has not rebuilt for that new focus.
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pump();
      expect(focus(), replay ? 'Replay actions' : '电视直播播放暂停');
      expect(await t.binding.handlePopRoute(), isTrue);
      await paint();
      expect(nav.canPop(), isTrue);
      expect(focus(), canvas);

      // The toolbar is now hidden. Back may arrive before its reveal frame.
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      expect(await t.binding.handlePopRoute(), isTrue);
      await paint();
      expect(focus(), canvas);
      expect(nav.canPop(), isTrue);
      // A focus request must not survive a loss of foreground between frames.
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await paint();
      expect(focus(), canvas);
      if (!replay) {
        await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await paint();
        expect(focus(), '房间列表');
        expect(await t.binding.handlePopRoute(), isTrue);
        await paint();
        expect(focus(), canvas);
        expect(nav.canPop(), isTrue);
      }
      expect(await t.binding.handlePopRoute(), isTrue);
      await paint();
      expect(nav.canPop(), isFalse);
      expect(returned, isTrue);
    });
  }


  testWidgets('TV exit protects a mirror clip through finalization', (t) async {
    final store = _MemLibrary()..setPreference('language', 'zh');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    store.setPreference('tv.noticeAccepted', true);
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('astra/intake'), (_) async => null);
    var exits = 0;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.pop') exits++;
      return null;
    });
    final services = _buildTestServices(store, television: true,
        operatingSystem: 'android', recordingOwner: true);
    final recorder = services.recorder;
    final clip = Object();
    var stopped = false;
    expect(recorder.trackMirror(clip, () async { stopped = true; }), isTrue);
    await t.pumpWidget(PureClient(services));
    await t.pumpAndSettle();
    Future<void> confirmExit() async {
      expect(await t.binding.handlePopRoute(), isTrue);
      await t.pumpAndSettle();
      expect(find.text('退出 PureLive？'), findsOneWidget);
      await press(t, LogicalKeyboardKey.arrowDown);
      await press(t, LogicalKeyboardKey.enter);
    }
    await confirmExit();
    expect(stopped, isFalse);
    expect(exits, 0);
    expect(find.text('正在录制或转码，请完成后再退出'), findsOneWidget);
    recorder.releaseMirror(clip);
    await confirmExit();
    expect(exits, 1);
    await t.pumpWidget(const SizedBox.shrink());
    await recorder.dispose();
  });

  testWidgets('desktop mirror stays active through cancellation and until the window hides', (t) async {
    final store = _MemLibrary()
      ..setPreference('language', 'zh')
      ..setPreference('dontAskExit', true)
      ..setPreference('exitChoose', 'minimize');
    final desktop = _CloseWindow();
    final services = _buildTestServices(store, desktop: desktop,
        operatingSystem: 'windows', recordingOwner: true);
    final recorder = services.recorder;
    final clip = Object();
    var stopped = false;
    expect(recorder.trackMirror(clip, () async { stopped = true; }), isTrue);
    await t.pumpWidget(PureClient(services));
    await t.pumpAndSettle();
    for (final explicit in [false, true]) {
      final decision = desktop.confirm!(explicit);
      await t.pumpAndSettle();
      expect(find.text('记住选择'), findsNothing);
      expect(find.textContaining('最小化或退出会结束镜像录像'), findsOneWidget);
      expect(find.textContaining('最小化时直播录制会继续'), findsNothing);
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();
      expect(await decision, CloseChoice.cancel);
    }
    expect(stopped, isFalse);
    expect(recorder.mirrorWriter, same(clip));
    // The dialog only approves the request. A failed native hide must
    // leave the movie running until the window confirms its transition.
    final hide = desktop.confirm!(false);
    await t.pumpAndSettle();
    await t.tap(find.text('最小化到托盘'));
    await t.pumpAndSettle();
    expect(await hide, CloseChoice.minimize);
    expect(stopped, isFalse);
    expect(recorder.mirrorWriter, same(clip));
    expect(store.preference('exitChoose'), 'minimize');
    recorder.releaseMirror(clip);
    expect(await desktop.confirm!(false), CloseChoice.minimize);
    expect(await desktop.confirm!(true), CloseChoice.exit);
    await t.pumpWidget(const SizedBox.shrink());
    await recorder.dispose();
  });

  testWidgets('TV Back before the exit dialog builds stays in the app', (t) async {
    final store = _MemLibrary()..setPreference('language', 'zh');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final services = _buildTestServices(store, television: true, operatingSystem: 'android');
    await t.pumpWidget(PureClient(services));
    await t.pumpAndSettle();

    // Two independent presses, with no Flutter frame in between.
    expect(await t.binding.handlePopRoute(), isTrue);
    expect(await t.binding.handlePopRoute(), isTrue);
    await t.pumpAndSettle();
    expect(find.text('退出 PureLive？'), findsNothing);

    // A later single press must still show the prompt until explicitly dismissed.
    expect(await t.binding.handlePopRoute(), isTrue);
    await t.pumpAndSettle();
    expect(find.text('退出 PureLive？'), findsOneWidget);
    expect(await t.binding.handlePopRoute(), isTrue);
    await t.pumpAndSettle();
    expect(find.text('退出 PureLive？'), findsNothing);

    // Another navigation can take ownership before the first frame.
    expect(await t.binding.handlePopRoute(), isTrue);
    expect(await t.binding.handlePopRoute(), isTrue);
    final nav = t.state<NavigatorState>(find.byType(Navigator).first);
    unawaited(nav.push<void>(MaterialPageRoute<void>(
      builder: (_) => const Scaffold(body: Text('New page')),
    )));
    await t.pumpAndSettle();
    expect(find.text('New page'), findsOneWidget);
    nav.pop();
    await t.pumpAndSettle();
    expect(find.text('退出 PureLive？'), findsOneWidget);
    expect(await t.binding.handlePopRoute(), isTrue);
    await t.pumpAndSettle();
  });

  group('Presentation Translation Host & Settings Tree Invariants', () {
    test('DefaultTranslationHost starts OFF with zero overhead and <=1 MultiView lease', () async {
      final store = _MemLibrary();
      final host = DefaultTranslationHost(
        store,
        flavor: TranslationBuildFlavor.standard,
      );
      addTearDown(host.dispose);

      expect(host.preferences.enabled, isFalse);
      expect(host.snapshot.state, TranslationRuntimeState.off);
      expect(host.snapshot.authorization.anyActive, isFalse);
      expect(host.activeMultiViewLeaseSlot, isNull);

      final r1 = Room(RoomId('direct', 'r1'), name: 'A', title: 'Live A');
      final r2 = Room(RoomId('direct', 'r2'), name: 'B', title: 'Live B');

      // While OFF: MultiView lease stays null even with sound slot active.
      host.updateMultiViewLease(
        soundSlot: 0,
        visibleRooms: [r1, r2],
        mixAudio: false,
      );
      expect(host.activeMultiViewLeaseSlot, isNull);

      // Standard flavor strictly coerces localOffline back to cloudByok.
      host.updatePreferences(
        host.preferences.copyWith(mode: TranslationMode.localOffline),
      );
      expect(host.preferences.mode, TranslationMode.cloudByok);

      // Enable translation -> single MultiView lease acquires after 300ms debounce.
      await host.setSessionEnabled(true);
      host.updateMultiViewLease(
        soundSlot: 0,
        visibleRooms: [r1, r2],
        mixAudio: false,
      );
      expect(host.activeMultiViewLeaseSlot, isNull);
      await Future<void>.delayed(const Duration(milliseconds: 340));
      expect(host.activeMultiViewLeaseSlot, 0);

      // Switching sound slot immediately revokes old lease before 300ms debounce!
      host.updateMultiViewLease(
        soundSlot: 1,
        visibleRooms: [r1, r2],
        mixAudio: false,
      );
      expect(host.activeMultiViewLeaseSlot, isNull);
      await Future<void>.delayed(const Duration(milliseconds: 340));
      expect(host.activeMultiViewLeaseSlot, 1);

      // Recording start immediately preempts running recording subtitle job.
      final captured = CapturedFile(
        'rec1.mp4',
        'Live A',
        'direct:r1',
        DateTime.now(),
        1024,
      );
      await host.startRecordingSubtitleJob(
        captured,
        const RecordingSubtitleExportOptions(
          targetLanguage: 'zh-CN',
          exportBilingual: true,
          exportTargetOnly: false,
          exportOriginalOnly: false,
          preferFastLogReuse: false,
        ),
      );
      expect(
        host.recordingSubtitleJob('rec1.mp4')?.phase,
        RecordingSubtitlePhase.queued,
      );
    });

    testWidgets(
      'Settings keeps strictly 12 top-level areas and mounts 实时字幕与翻译 inside 弹幕设置 + global search',
      (t) async {
        t.view.physicalSize = const Size(1100, 820);
        t.view.devicePixelRatio = 1.0;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);

        final store = _MemLibrary()..setPreference('language', 'zh');
        final host = DefaultTranslationHost(store);
        addTearDown(host.dispose);
        final services = _buildTestServices(store, translation: host);

        await t.pumpWidget(PureClient(services));
        await t.pumpAndSettle();

        // Open Settings from the wide navigation rail.
        final settingsNav = find.text('设置').first;
        await t.tap(settingsNav);
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));

        // Verify strictly 12 top-level _SettingsArea items (NO 13th entry added!).
        const expectedAreas = [
          '外观与主题',
          '导航与布局',
          '播放与解码',
          '弹幕设置',
          '录制与通知',
          '账号与隐私',
          '平台与刷新',
          'IPTV 直播源',
          '备份与同步',
          '遥控与投屏',
          '通用与网络',
          '关于与更新',
        ];
        for (final areaTitle in expectedAreas) {
          expect(find.text(areaTitle), findsAtLeastNWidgets(1));
        }
        // 实时字幕与翻译 must NOT appear as a top-level area in the left tree!
        expect(
          find.byKey(const ValueKey('setting.live_translation')),
          findsNothing,
        );

        // Tap 弹幕设置 (_SettingsArea.chat) -> reveals 实时字幕与翻译 subpage entry!
        await t.tap(find.text('弹幕设置').first);
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        expect(
          find.byKey(const ValueKey('setting.live_translation')),
          findsOneWidget,
        );

        // Tap 实时字幕与翻译 -> pushes TranslationSettingsPanel inside detail pane.
        await t.tap(find.byKey(const ValueKey('setting.live_translation')));
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        expect(find.byType(TranslationSettingsPanel), findsOneWidget);

        // Global settings search finds translation entries under _SettingsArea.chat.
        await t.enterText(find.byType(TextField).first, '字幕');
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        expect(find.text('实时字幕与翻译'), findsAtLeastNWidgets(1));

        // Search '术语表' in global settings search -> finds translation sub-item!
        final searchField = find.byType(TextField).first;
        await t.enterText(searchField, '术语表');
        await t.pumpAndSettle();
        expect(find.text('术语表管理'), findsOneWidget);
      },
    );

    test('r3 P0-1 default speechSharesTextCredentials=false & P1-9 detachRoom restores subtitle lease and direct room switch acquires cleanly', () async {
      final store = _MemLibrary();
      final host = DefaultTranslationHost(store);
      addTearDown(host.dispose);

      // P0-1: Fallback DefaultTranslationHost also defaults speechSharesTextCredentials to false.
      expect(host.cloudSpeechSharesTextCredentials, isFalse);

      // P1-9: attachRoom(roomA, decA) -> direct attachRoom(roomB, decB) -> detachRoom(roomB)
      // must release decA's lease, acquire decB's lease without self-invalidation,
      // and release decB's lease on detachRoom!
      await host.setSessionEnabled(true);
      final decA = _SubtitleFakeDecoder();
      final decB = _SubtitleFakeDecoder();
      addTearDown(decA.close);
      addTearDown(decB.close);
      final roomA = Room(RoomId('direct', 'ra'), name: 'A', title: 'Room A');
      final roomB = Room(RoomId('direct', 'rb'), name: 'B', title: 'Room B');

      host.attachRoom(roomA, decoder: decA);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(decA.visibleCalls, [false]);

      // Direct room switch without prior manual detachRoom!
      host.attachRoom(roomB, decoder: decB);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(decA.visibleCalls, [false, true]);
      expect(decA.selectedTrackCalls, ['sub-1']);
      expect(decB.visibleCalls, [false]);

      // Detach roomB -> must release decB's lease (previously lost when fields cleared before restore).
      host.detachRoom(roomB.id.key);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(decB.visibleCalls, [false, true]);
      expect(decB.selectedTrackCalls, ['sub-1']);
    });
  });
}
