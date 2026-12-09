import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/src/video_controller/android_video_controller/real.dart';
import 'package:media_kit_video/src/video_controller/platform_video_controller.dart';

const _channel = MethodChannel('com.alexmercerind/media_kit_video');

/// Keeps a real idle native handle for decoder discovery; records output
/// commands without handing a fake Android Surface pointer to native code.
class _RecordingNative extends NativePlayer {
  new() : super(configuration: const PlayerConfiguration());

  final properties = <String, String>{};
  final writes = <String>[];
  Future<void> Function(String, String)? beforeSet;

  @override
  Future<void> setPropertyAsync(String property, String value) async {
    await beforeSet?.call(property, value);
    writes.add('$property=$value');
    properties[property] = value;
  }
}

class _Player implements Player {
  new(this.platform);

  @override
  PlatformPlayer? platform;

  Future<int>? pendingHandle;
  @override
  Future<int> get handle => pendingHandle ?? platform!.handle;

  @override
  PlayerStream get stream => platform!.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _surface(int handle, int wid) async {
  final done = Completer<void>();
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
    _channel.name,
    const StandardMethodCodec().encodeMethodCall(
      MethodCall('VideoOutput.Resize', {
        'handle': handle,
        'id': 1,
        'wid': wid,
        'rect': const {'left': 0, 'top': 0, 'width': 640, 'height': 360},
      }),
    ),
    (_) => done.complete(),
  );
  await done.future;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('G02.11: a Surface published during create remains attached after initialization', () async {
    MediaKit.ensureInitialized();
    final native = _RecordingNative();
    final player = _Player(native);
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(_channel, (call) async {
        if (call.method == 'VideoOutputManager.Create') {
          await _surface(await native.handle, 123);
          // Allow the early callback to finish before the create reply, as a
          // vendor platform channel can do. No real source or network is used.
          await Future<void>.delayed(const Duration(seconds: 1));
        }
        return null;
      });
    addTearDown(() async {
      await native.dispose();
      messenger.setMockMethodCallHandler(_channel, null);
    });
    await AndroidVideoController.create(player, const VideoControllerConfiguration(vo: 'gpu', hwdec: 'no'));
    expect(native.properties['wid'], '123');
    expect(native.properties['vid'], 'auto');
    expect(native.properties['vo'], 'gpu', reason: 'startup defaults must not overwrite the available Surface');
  });

  test('G02.11: a Surface arriving during initial properties cannot interleave native writes', () async {
    MediaKit.ensureInitialized();
    final native = _RecordingNative();
    final reached = Completer<void>();
    final release = Completer<void>();
    native.beforeSet = (key, _) async {
      if (key == 'force-window') {
        reached.complete();
        await release.future;
      }
    };
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(_channel, (_) async => null);
    addTearDown(() async {
      if (!release.isCompleted) release.complete();
      await native.dispose();
      messenger.setMockMethodCallHandler(_channel, null);
    });
    final creating = AndroidVideoController.create(
      _Player(native),
      const VideoControllerConfiguration(vo: 'gpu', hwdec: 'no'),
    );
    await reached.future;
    await _surface(await native.handle, 456);
    await Future<void>.delayed(const Duration(seconds: 1));
    final earlyWrites = List<String>.of(native.writes);
    release.complete();
    await creating;
    expect(earlyWrites, isNot(contains('vo=gpu')), reason: 'the Surface callback must wait for initial options');
    expect(native.properties['wid'], '456');
    expect(native.properties['vo'], 'gpu');
  });

  test('G02.11: creation without a Surface completes and a later callback enables video', () async {
    MediaKit.ensureInitialized();
    final native = _RecordingNative();
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(_channel, (_) async => null);
    addTearDown(() async {
      await native.dispose();
      messenger.setMockMethodCallHandler(_channel, null);
    });
    await AndroidVideoController.create(
      _Player(native),
      const VideoControllerConfiguration(vo: 'gpu', hwdec: 'no'),
    ).timeout(const Duration(seconds: 3));
    expect(native.properties['vo'], 'null');
    expect(native.properties['vid'], 'auto', reason: 'decoding must start before some devices publish a Surface');
    await _surface(await native.handle, 789);
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(native.properties['wid'], '789');
    expect(native.properties['vo'], 'gpu');
  });

  test('339 viewport rechecks slot ownership after waiting for the native handle', () async {
    MediaKit.ensureInitialized();
    final native = _RecordingNative();
    final player = _Player(native);
    final calls = <MethodCall>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(_channel, (call) async {
        if (call.method == 'VideoOutputManager.Create') return true;
        calls.add(call);
        return null;
      });
    addTearDown(() async {
      await native.dispose();
      messenger.setMockMethodCallHandler(_channel, null);
    });
    final controller = await AndroidVideoController.create(
      player,
      const VideoControllerConfiguration(vo: 'mediacodec_embed', hwdec: 'mediacodec', useAndroidSurfaceView: true),
    );
    final handle = await native.handle;
    final waiting = Completer<int>();
    player.pendingHandle = waiting.future;
    final old = controller.acquireSurfaceViewport();
    final oldHide = controller.setSurfaceViewport(left: 0, top: 0, width: 1, height: 1, visible: false, owner: old);
    final current = controller.acquireSurfaceViewport();
    final newShow = controller.setSurfaceViewport(
      left: 20,
      top: 30,
      width: 640,
      height: 360,
      mirrored: true,
      owner: current,
    );
    waiting.complete(handle);
    await Future.wait([oldHide, newShow]);
    final viewports = calls.where((call) => call.method == 'VideoOutputManager.SetSurfaceViewport').toList();
    expect(viewports, hasLength(1));
    expect(viewports.single.arguments, containsPair('visible', true));
    expect(viewports.single.arguments, containsPair('mirrored', true));
    expect(viewports.single.arguments, containsPair('left', '20'));
  });

  for (final blocked in ['vo', 'wid']) {
    test('339 delayed $blocked cannot outlive detach or release the native Surface early', () async {
      MediaKit.ensureInitialized();
      final native = _RecordingNative();
      final player = _Player(native);
      final nativeDisposals = <List<String>>[];
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        ..setMockMethodCallHandler(_channel, (call) async {
          if (call.method == 'VideoOutputManager.Create') return true;
          if (call.method == 'VideoOutputManager.Dispose') nativeDisposals.add(List.of(native.writes));
          return null;
        });
      final reached = Completer<void>();
      final release = Completer<void>();
      addTearDown(() async {
        if (!release.isCompleted) release.complete();
        await native.dispose();
        messenger.setMockMethodCallHandler(_channel, null);
      });
      final controller = await AndroidVideoController.create(
        player,
        const VideoControllerConfiguration(vo: 'mediacodec_embed', hwdec: 'mediacodec', useAndroidSurfaceView: true),
      );
      native.beforeSet = (property, value) async {
        if (property == blocked && (blocked != 'wid' || value == '222') && !reached.isCompleted) {
          reached.complete();
          await release.future;
        }
      };
      final handle = await native.handle;
      await _surface(handle, 222);
      await reached.future;
      await _surface(handle, 333);
      final retiring = native.release.last();
      await Future<void>.delayed(const Duration(seconds: 3));
      expect(
        nativeDisposals,
        isEmpty,
        reason: 'The outer quarantine owns the deadline; two seconds cannot release WID',
      );
      release.complete();
      await retiring;
      expect(nativeDisposals, hasLength(1));
      expect(nativeDisposals.single.sublist(nativeDisposals.single.length - 2), ['vo=null', 'wid=0']);
      expect(
        native.writes,
        isNot(contains('wid=333')),
        reason: 'A queued old bind is fenced as soon as retirement begins',
      );
      expect(native.properties['vo'], 'null');
      expect(native.properties['wid'], '0');
      final writes = List<String>.of(native.writes);
      await _surface(handle, 444);
      await controller.setVideoOutputDriver('gpu');
      await controller.setVideoOutputEnabled(true);
      expect(native.writes, writes, reason: 'No late callbacks or presentation requests may write after retirement');
    });
  }

  test('339 early SurfaceView Resize (id=0) before Create resolves keeps SurfaceView physical size', () async {
    MediaKit.ensureInitialized();
    final native = _RecordingNative();
    final player = _Player(native);
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(_channel, (call) async {
        if (call.method == 'VideoOutputManager.Create') {
          final handle = await native.handle;
          final done = Completer<void>();
          await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
            _channel.name,
            const StandardMethodCodec().encodeMethodCall(
              MethodCall('VideoOutput.Resize', {
                'handle': handle,
                'id': 0,
                'wid': 777,
                'rect': const {'left': 0, 'top': 0, 'width': 1920, 'height': 1080},
              }),
            ),
            (_) => done.complete(),
          );
          await done.future;
          return true;
        }
        return null;
      });
    addTearDown(() async {
      await native.dispose();
      messenger.setMockMethodCallHandler(_channel, null);
    });
    final controller = await AndroidVideoController.create(
      player,
      const VideoControllerConfiguration(vo: 'mediacodec_embed', hwdec: 'mediacodec', useAndroidSurfaceView: true),
    );
    expect(controller.usesAndroidSurfaceView, isTrue);
    expect(native.properties['wid'], '777');
    expect(native.properties['android-surface-size'], '1920x1080');
    expect(native.properties['vo'], 'mediacodec_embed');
  });

  test('339 early Resize (id=0) reconciles cleanly when Create falls back to SurfaceProducer', () async {
    MediaKit.ensureInitialized();
    final native = _RecordingNative();
    final player = _Player(native);
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(_channel, (call) async {
        if (call.method == 'VideoOutputManager.Create') {
          final handle = await native.handle;
          final done = Completer<void>();
          await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
            _channel.name,
            const StandardMethodCodec().encodeMethodCall(
              MethodCall('VideoOutput.Resize', {
                'handle': handle,
                'id': 0,
                'wid': 888,
                'rect': const {'left': 0, 'top': 0, 'width': 1280, 'height': 720},
              }),
            ),
            (_) => done.complete(),
          );
          await done.future;
          return false;
        }
        return null;
      });
    addTearDown(() async {
      await native.dispose();
      messenger.setMockMethodCallHandler(_channel, null);
    });
    final controller = await AndroidVideoController.create(
      player,
      const VideoControllerConfiguration(vo: 'mediacodec_embed', hwdec: 'mediacodec', useAndroidSurfaceView: true),
    );
    expect(controller.usesAndroidSurfaceView, isFalse);
    expect(controller.rect.value, const Rect.fromLTWH(0, 0, 1280, 720));
    expect(native.properties['wid'], '888');
    expect(native.properties['android-surface-size'], '1280x720');
    expect(native.properties['vo'], 'gpu');
  });
}
