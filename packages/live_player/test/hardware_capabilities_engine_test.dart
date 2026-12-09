import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_player/live_player.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

class _HeldNative extends NativePlayer {
  new() : super(configuration: const PlayerConfiguration());
  final reached = Completer<void>();
  final allow = Completer<void>();
  final decoderWrites = <String>[];

  @override
  Future<void> get waitForPlayerInitialization async {
    await super.waitForPlayerInitialization;
    if (!reached.isCompleted) reached.complete();
    await allow.future;
  }

  @override
  Future<void> setPropertyAsync(String key, String value) async {
    // The real idle handle stays vo/ao=null. Observe policy commands without
    // opening media, creating a render context, or touching a GPU device.
    if (key == 'hwdec') decoderWrites.add(value);
  }
}

class _Player implements Player {
  new(this.platform);
  @override
  PlatformPlayer? platform;
  @override
  Future<int> get handle => platform!.handle;
  @override
  PlayerStream get stream => platform!.stream;
  @override
  PlayerState get state => platform!.state;
  @override
  Future<void> dispose() => platform!.dispose();
  @override
  Future<void> open(Playable source, {bool play = true}) async {}
  @override
  Future<void> stop() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Captures the factory argument, independently of renderer lifecycle tests.
class _VideoController implements VideoController {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('issue300 engine waits for its native instance before applying compiled decoder capabilities', () async {
    final libraryWasUninitialized = NativePlayer.initializedLibraryPath == null;
    final changes = <MpvHardwareCapabilities>[];
    final subscription = watchMpvHardwareCapabilities().listen(changes.add);
    await Future<void>.delayed(const Duration(seconds: 1));
    if (libraryWasUninitialized) expect(changes.last.deviceTypes, isNull);
    final previousTest = NativePlayer.test;
    NativePlayer.test = true;
    _HeldNative? native;
    MpvEngine? engine;
    VideoControllerConfiguration? suppliedConfiguration;
    addTearDown(() async {
      final instance = native;
      if (instance != null && !instance.allow.isCompleted) instance.allow.complete();
      final currentEngine = engine;
      if (currentEngine != null) {
        await currentEngine.dispose();
      } else if (instance != null) {
        await instance.dispose();
      }
      await subscription.cancel();
      NativePlayer.test = previousTest;
    });
    final creating = MpvEngine.create(
      config: const MpvEngineConfig(platform: MpvPlatform.linux, customOutput: true, hardwareDecoder: 'vulkan'),
      createPlayer: () {
        native = _HeldNative();
        return _Player(native);
      },
      createVideoController: (player, configuration) {
        expect(identical(player.platform, native), isTrue);
        suppliedConfiguration = configuration;
        return _VideoController();
      },
    );
    for (var turn = 0; turn < 6 && native == null; turn++) {
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    expect(native, isNotNull);
    await native!.reached.future.timeout(const Duration(seconds: 3));
    if (libraryWasUninitialized) expect(changes.last.deviceTypes, isNull);
    expect(
      suppliedConfiguration,
      isNull,
      reason: 'No stale unknown snapshot may configure the controller before native readiness',
    );
    expect(native!.decoderWrites, isEmpty);
    native!.allow.complete();
    engine = await creating.timeout(const Duration(seconds: 3));
    await Future<void>.delayed(const Duration(seconds: 1));
    final observed = readMpvHardwareCapabilities(native!.nativeLibraryPath);
    expect(changes.last, observed);
    final expectedDecoder = observed.supports('vulkan') == false ? 'auto-copy' : 'vulkan-copy';
    expect(
      refreshMpvHardwareCapabilitiesForLibrary(null).deviceTypes,
      isNull,
      reason: 'A missing instance identity cannot borrow the initialized global library',
    );
    expect(readMpvHardwareCapabilities('').deviceTypes, isNull);
    expect(suppliedConfiguration!.hwdec, expectedDecoder);
    expect(suppliedConfiguration!.vo, 'libmpv');
    expect(suppliedConfiguration!.enableHardwareAcceleration, isTrue);
    await engine.open(EngineMedia(uri: Uri.parse('https://example.invalid/generated.mp4')));
    expect(native!.decoderWrites, [expectedDecoder]);
    final output = Platform.environment['PURELIVE_ISSUE300_ENGINE_RECEIPT'];
    if (output != null) {
      final file = File(output);
      expect(file.existsSync(), isFalse);
      await file.writeAsString(
        jsonEncode({
          'selected_library_path': native!.nativeLibraryPath,
          'compiled_device_types': observed.deviceTypes?.toList(),
          'vulkan_compiled': observed.supports('vulkan'),
          'controller_hwdec': suppliedConfiguration!.hwdec,
          'open_hwdec': native!.decoderWrites.single,
          'renderer_created': false,
          'native_media_opened': false,
        }),
      );
    }
  }, skip: !Platform.isLinux);
}
