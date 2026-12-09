import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

class _StubStreams implements PlayerStream {
  @override
  Stream<bool> get playing => const Stream.empty();
  @override
  Stream<bool> get completed => const Stream.empty();
  @override
  Stream<bool> get buffering => const Stream.empty();
  @override
  Stream<VideoParams> get videoParams => const Stream.empty();
  @override
  Stream<AudioParams> get audioParams => const Stream.empty();
  @override
  Stream<Duration> get position => const Stream.empty();
  @override
  Stream<Duration> get duration => const Stream.empty();
  @override
  Stream<PlayerLog> get log => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubPlayer implements Player {
  @override
  PlatformPlayer? get platform => null;
  @override
  PlayerStream get stream => _StubStreams();
  @override
  PlayerState get state => const PlayerState();
  @override
  Future<void> open(Playable source, {bool play = true}) async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubController implements VideoController {
  new({required this.usesAndroidSurfaceView});
  @override
  final bool usesAndroidSurfaceView;
  final drivers = <String>[];
  @override
  Future<void> setVideoOutputDriver(String vo) async {
    drivers.add(vo);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SurfaceSlotProbe extends StatefulWidget {
  const new();

  @override
  State<_SurfaceSlotProbe> createState() => _SurfaceSlotProbeState();
}

class _SurfaceSlotProbeState extends State<_SurfaceSlotProbe> {
  bool _acquired = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_acquired) {
      _acquired = true;
      AndroidSurfaceViewOverlay.acquire();
    }
  }

  @override
  void dispose() {
    if (_acquired) {
      _acquired = false;
      AndroidSurfaceViewOverlay.release();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

void main() {
  group('MpvEngineConfig.useAndroidSurfaceView', () {
    test('uses mediacodec_embed + mediacodec on Android when enabled with hardware decoding', () {
      const config = MpvEngineConfig(androidSurfaceView: true);
      expect(config.useAndroidSurfaceView, isTrue);
      expect(config.videoOutput, 'mediacodec_embed');
      expect(config.preferredHardwareDecoder, 'mediacodec');
      expect(config.hwdecFor(software: true), 'no');
    });

    test('falls back to texture path when hardware decoding is off', () {
      const config = MpvEngineConfig(hardwareDecoding: false, androidSurfaceView: true);
      expect(config.useAndroidSurfaceView, isFalse);
      expect(config.videoOutput, isNull);
      expect(config.preferredHardwareDecoder, 'no');
    });

    test('falls back when custom output picks a non-mediacodec_embed driver', () {
      const config = MpvEngineConfig(customOutput: true, videoOutputDriver: 'gpu-next', androidSurfaceView: true);
      expect(config.useAndroidSurfaceView, isFalse);
      expect(config.videoOutput, 'gpu-next');
    });

    test('stays enabled when custom output explicitly picks mediacodec_embed', () {
      const config = MpvEngineConfig(
        customOutput: true,
        videoOutputDriver: 'mediacodec_embed',
        androidSurfaceView: true,
      );
      expect(config.useAndroidSurfaceView, isTrue);
      expect(config.videoOutput, 'mediacodec_embed');
      expect(config.preferredHardwareDecoder, 'mediacodec');
    });

    test('is always disabled on non-Android platforms', () {
      const config = MpvEngineConfig(platform: MpvPlatform.windows, androidSurfaceView: true);
      expect(config.useAndroidSurfaceView, isFalse);
    });
  });

  group('AndroidSurfaceViewOverlay', () {
    test('ref-counts active state cleanly', () {
      expect(AndroidSurfaceViewOverlay.active.value, isFalse);
      AndroidSurfaceViewOverlay.acquire();
      expect(AndroidSurfaceViewOverlay.active.value, isTrue);
      AndroidSurfaceViewOverlay.acquire();
      expect(AndroidSurfaceViewOverlay.active.value, isTrue);
      AndroidSurfaceViewOverlay.release();
      expect(AndroidSurfaceViewOverlay.active.value, isTrue);
      AndroidSurfaceViewOverlay.release();
      expect(AndroidSurfaceViewOverlay.active.value, isFalse);
      // Extra release must stay safe at 0.
      AndroidSurfaceViewOverlay.release();
      expect(AndroidSurfaceViewOverlay.active.value, isFalse);
    });

    testWidgets('defers ancestor notification during build and dispose passes', (tester) async {
      final showSlot = ValueNotifier<bool>(true);
      addTearDown(showSlot.dispose);

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ValueListenableBuilder<bool>(
            valueListenable: AndroidSurfaceViewOverlay.active,
            builder: (context, active, child) => Column(children: [Text(active ? 'transparent' : 'opaque'), child!]),
            child: ValueListenableBuilder<bool>(
              valueListenable: showSlot,
              builder: (context, visible, _) => visible ? const _SurfaceSlotProbe() : const SizedBox.shrink(),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.pump();
      expect(find.text('transparent'), findsOneWidget);

      showSlot.value = false;
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.pump();
      expect(find.text('opaque'), findsOneWidget);
    });
  });

  group('339 MpvEngine SurfaceView gating', () {
    test('gates setVideoOutputDriver and trace on controller.usesAndroidSurfaceView', () async {
      final traces = <String>[];
      final activeController = _StubController(usesAndroidSurfaceView: true);
      final activeEngine = await MpvEngine.create(
        config: const MpvEngineConfig(androidSurfaceView: true),
        onBufferingSnapshot: traces.add,
        createPlayer: _StubPlayer.new,
        createVideoController: (_, _) => activeController,
      );
      addTearDown(activeEngine.dispose);

      await activeEngine.open(EngineMedia(uri: Uri.parse('https://example.invalid/live.flv')));
      await activeEngine.open(
        EngineMedia(uri: Uri.parse('https://example.invalid/live.flv'), decoder: DecoderMode.software),
      );
      expect(activeController.drivers, ['mediacodec_embed', 'gpu']);
      expect(traces.any((line) => line.contains('vo=mediacodec_embed surfaceView=true')), isTrue);
      expect(traces.any((line) => line.contains('vo=gpu surfaceView=true')), isTrue);

      final fallbackTraces = <String>[];
      final fallbackController = _StubController(usesAndroidSurfaceView: false);
      final fallbackEngine = await MpvEngine.create(
        config: const MpvEngineConfig(androidSurfaceView: true),
        onBufferingSnapshot: fallbackTraces.add,
        createPlayer: _StubPlayer.new,
        createVideoController: (_, _) => fallbackController,
      );
      addTearDown(fallbackEngine.dispose);

      await fallbackEngine.open(EngineMedia(uri: Uri.parse('https://example.invalid/live.flv')));
      expect(fallbackController.drivers, isEmpty);
      expect(fallbackTraces.any((line) => line.contains('surfaceView=false fallback=true')), isTrue);
    });
  });
}
