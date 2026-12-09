import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_player/live_player.dart';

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
}
