import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:nativeapi/nativeapi.dart' as native;
import 'package:pure_live/app/desktop/app_window_api.dart';
import 'package:pure_live/app/desktop/close_dialog.dart';
import 'package:pure_live/app/desktop/desktop_window.dart';
import 'package:pure_live/app/desktop/normal_close_port.dart';
import 'package:pure_live/app/desktop/uninstall_shutdown.dart';
import 'package:pure_live/shared/watch_history/watch_journal_recorder.dart';

import '../features/live_play/live_play_support.dart';
import '../support.dart';

const _channel = MethodChannel('pure_live/window_close');
const _startup = MethodChannel('pure_live/window_startup');
const _codec = StandardMethodCodec();
Future<Object?> _incoming(MethodChannel channel, String method, Object? args) {
  final result = Completer<Object?>();
  ui.channelBuffers.push(channel.name, _codec.encodeMethodCall(MethodCall(method, args)), (data) {
    try {
      result.complete(data == null ? null : _codec.decodeEnvelope(data));
    } on Object catch (error, stack) {
      result.completeError(error, stack);
    }
  });
  return result.future;
}

final class _Window extends native.Window {
  new() : super.borrowed(0);
  int closes = 0;
  int released = 0;
  @override
  native.WindowId get id => 51;
  @override
  bool get isMaximized => false;
  @override
  bool close() {
    closes++;
    return true;
  }

  @override
  void dispose() {
    released++;
  }
}

final class _Required extends native.EventRequest {
  new() : super.borrowed(0);
  int cancellations = 0;
  @override
  bool cancel() {
    cancellations++;
    return false;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppWindowApi host;
  late _Window window;
  late FutureOr<void> Function(native.WindowEvent) deliver;
  late List<MethodCall> calls;
  late FutureOr<Object?> Function(MethodCall) answer;
  setUp(() {
    calls = [];
    window = _Window();
    answer = (call) => switch (call.method) {
      'getOwner' => {'generation': 73},
      'ready' => true,
      'reserveApprovedExit' => {'generation': 73, 'ticket': 4},
      'release' => true,
      'approve' => false,
      _ => throw MissingPluginException(),
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      return await answer(call);
    });
    host = AppWindowApi(
      resolve: () => window,
      listen: (callback) {
        deliver = callback;
        return 1;
      },
      unlisten: (_) {},
      normalClosePort: () => NormalClosePort(channel: _channel),
    );
  });
  tearDown(() async {
    await deliver(const native.WindowClosedEvent(windowId: 51));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_startup, null);
  });
  test('ready port owns normal close; a required nativeapi observation is not a veto or second decision', () async {
    await host.ensureInitialized();
    await host.setPreventClose(true);
    var decisions = 0;
    await host.enableNormalClose(() async {
      decisions++;
    });
    final request = _Required();
    await deliver(native.WindowCloseRequestedEvent(windowId: 51, request: request));
    expect(request.cancellations, 0);
    expect(decisions, 0);
    await _incoming(_channel, 'closeRequested', {'generation': 73, 'ticket': 1});
    expect(decisions, 1);
    expect(window.closes, 0);
    expect(calls.last.method, 'release');
  });
  for (final action in <CloseAction?>[null, CloseAction.minimize]) {
    test('real WindowCloser cancel or minimize releases port without any destroy: $action', () async {
      await host.ensureInitialized();
      final store = await LiveStore.memory(cipher: FakeCipher());
      addTearDown(store.close);
      var minimized = 0;
      final closer = WindowCloser(
        settings: store.settings,
        primary: true,
        hasTray: () => false,
        recordings: () => 0,
        ask: ({required tray, required recording, required askRemember, required remember}) async =>
            action == null ? null : (action: action, remember: false),
        hide: () async {},
        minimize: () async {
          minimized++;
        },
        show: () async {},
        failed: () {
          fail('Unexpected close failure');
        },
        exit: () => finishDesktopWindowExit(store: store, setPreventClose: host.setPreventClose, destroy: host.destroy),
      );
      await host.enableNormalClose(closer.close);
      await _incoming(_channel, 'closeRequested', {'generation': 73, 'ticket': 2});
      expect(window.closes, 0);
      expect(calls.where((c) => c.method == 'approve'), isEmpty);
      expect(calls.where((c) => c.method == 'release'), hasLength(1));
      expect(minimized, action == null ? 0 : 1);
    });
  }
  test(
    'real journal finish precedes native approve; queued Future completes only after addressed WindowClosed',
    () async {
      await host.ensureInitialized();
      await host.setPreventClose(true);
      final now = DateTime.utc(2026, 12, 4, 12);
      final store = await LiveStore.memory(cipher: FakeCipher(), now: () => now);
      final engine = FakeEngine()..onOpen = (_) async {};
      final session = fakeSession(engine);
      final room = LiveRoom(platform: SiteIds.iptv, roomId: 'generated-owned-hls', title: 'Generated test');
      var ownerAlive = true;
      final recorder = WatchJournalRecorder(
        store: store,
        session: session,
        room: () => room,
        now: () => now,
        mayStart: () => ownerAlive,
      );
      addTearDown(() async {
        recorder.close();
        await session.dispose();
        await store.close();
      });
      await store.settings.set(Settings.watchJournalEnabled, true);
      await session.open(
        PlaybackRequest(
          site: room.platform,
          plan: PlaybackPlan(sources: const [LineSource(LivePlayLine('https://media.example.test/generated.mp4'))]),
        ),
      );
      engine
        ..emit(const EngineBuffering(buffering: false))
        ..emit(const EnginePlaying(playing: true));
      await pumpEventQueue();
      await store.watchJournal.drained;
      expect(await store.watchJournal.list(), hasLength(1));
      final writerEntered = Completer<void>();
      final writerRelease = Completer<void>();
      final writer = store.database.transaction(() async {
        writerEntered.complete();
        await writerRelease.future;
      });
      await writerEntered.future;
      final approveEntered = Completer<void>();
      final nativeResult = Completer<bool>();
      final normal = answer;
      answer = (call) async {
        if (call.method == 'approve') {
          final rows = await store.watchJournal.list();
          expect(rows, hasLength(2));
          expect(rows.first.kind, WatchJournalKind.stopped);
          expect(rows.first.reason, WatchStopReason.exitRequested);
          approveEntered.complete();
          return await nativeResult.future;
        }
        return await normal(call);
      };
      await host.enableNormalClose(
        () => finishDesktopWindowExit(store: store, setPreventClose: host.setPreventClose, destroy: host.destroy),
      );
      var completed = false;
      final closing = _incoming(_channel, 'closeRequested', {'generation': 73, 'ticket': 3}).then((value) {
        completed = true;
        return value;
      });
      try {
        await pumpEventQueue();
        expect(calls.where((c) => c.method == 'approve'), isEmpty);
      } finally {
        writerRelease.complete();
        await writer;
      }
      await approveEntered.future;
      await pumpEventQueue();
      expect(completed, isFalse);
      expect(window.closes, 0);
      ownerAlive = false;
      await deliver(const native.WindowClosedEvent(windowId: 51));
      expect(await closing, isFalse);
      nativeResult.complete(false); // Release mock resource after host proof, never a success reply.
      await store.watchJournal.drained;
      final finalRows = await store.watchJournal.list();
      expect(finalRows, hasLength(2));
      expect(finalRows.map((r) => r.session).toSet(), hasLength(1));
      expect(calls.where((c) => c.method == 'release'), isEmpty);
      expect(window.released, 1);
    },
  );
  test('dedicated close channel leaves the existing uninstall startup handler installed', () async {
    await host.ensureInitialized();
    var uninstallExits = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _startup,
      (_) async => null,
    );
    final uninstall = WindowsUninstallHandler(() async {
      uninstallExits++;
    });
    addTearDown(uninstall.dispose);
    await uninstall.connect();
    await host.enableNormalClose(() async {});
    await _incoming(_startup, 'shutdownForUninstall', null);
    await pumpEventQueue();
    expect(uninstallExits, 1);
    await _incoming(_channel, 'closeRequested', {'generation': 73, 'ticket': 5});
    expect(calls.last.method, 'release');
  });
}
