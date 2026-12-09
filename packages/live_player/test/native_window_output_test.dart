import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

class _Streams implements PlayerStream {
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

class _Player implements Player {
  @override
  PlatformPlayer? get platform => null;
  @override
  PlayerStream get stream => _Streams();
  @override
  PlayerState get state => const PlayerState();
  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Revision extends ValueNotifier<int> {
  new() : super(0);
  bool get observed => hasListeners;
}

class _Controller implements VideoController {
  @override
  final _Revision frameRevision = _Revision();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final driver in ['gpu', 'gpu-next', 'direct3d', 'sdl']) {
    test('337 Windows $driver own window is not a Flutter presented-frame source', () async {
      final controller = _Controller();
      final engine = await MpvEngine.create(
        config: MpvEngineConfig(platform: MpvPlatform.windows, customOutput: true, videoOutputDriver: driver),
        createPlayer: _Player.new,
        createVideoController: (_, _) => controller,
      );
      try {
        expect(engine.reportsFrames, isFalse, reason: 'Independent VO has no mailbox presentation heartbeat');
        expect(controller.frameRevision.observed, isFalse);
      } finally {
        await engine.dispose();
        controller.frameRevision.dispose();
      }
    });
  }
  test('337 default Windows texture keeps its actual frame heartbeat', () async {
    final controller = _Controller();
    final engine = await MpvEngine.create(
      config: const MpvEngineConfig(platform: MpvPlatform.windows),
      createPlayer: _Player.new,
      createVideoController: (_, _) => controller,
    );
    try {
      expect(engine.reportsFrames, isTrue);
      expect(controller.frameRevision.observed, isTrue);
    } finally {
      await engine.dispose();
      controller.frameRevision.dispose();
    }
  });

  test('337 standalone mode is explicit, bounded to desktop and leaves embedded defaults intact', () {
    for (final platform in [MpvPlatform.windows, MpvPlatform.linux]) {
      final enabled = MpvEngineConfig(platform: platform, standaloneWindow: true);
      expect(enabled.usesStandaloneWindow, isTrue);
      expect(enabled.videoOutput, 'gpu-next');
      expect(enabled.reportsEmbeddedFrames, isFalse);
      expect(
        MpvEngineConfig(platform: platform, standaloneWindow: true, hardwareDecoding: false).preferredHardwareDecoder,
        'no',
      );
    }
    for (final platform in [MpvPlatform.android, MpvPlatform.ios, MpvPlatform.macos]) {
      final ignored = MpvEngineConfig(platform: platform, standaloneWindow: true);
      final old = MpvEngineConfig(platform: platform);
      expect(ignored.usesStandaloneWindow, isFalse);
      expect(ignored.videoOutput, old.videoOutput);
      expect(ignored.preferredHardwareDecoder, old.preferredHardwareDecoder);
    }
    expect(const MpvEngineConfig(platform: MpvPlatform.linux).videoOutput, 'libmpv');
    expect(const MpvEngineConfig(platform: MpvPlatform.linux).preferredHardwareDecoder, 'vaapi,auto-copy');
    expect(
      const MpvEngineConfig(platform: MpvPlatform.linux, standaloneWindow: true).preferredHardwareDecoder,
      'auto-safe',
    );
    expect(
      const MpvEngineConfig(
        platform: MpvPlatform.windows,
        customOutput: true,
        videoOutputDriver: 'libmpv',
      ).reportsEmbeddedFrames,
      isTrue,
    );
    expect(
      const MpvEngineConfig(
        platform: MpvPlatform.windows,
        customOutput: true,
        videoOutputDriver: 'null',
      ).reportsEmbeddedFrames,
      isFalse,
    );
  });

  testWidgets('337 LiveVideoView renders standalone mpv placeholder when standalone window is active', (tester) async {
    final controller = _Controller();
    final engine = await MpvEngine.create(
      config: const MpvEngineConfig(platform: MpvPlatform.linux, standaloneWindow: true),
      createPlayer: _Player.new,
      createVideoController: (_, _) => controller,
    );
    final session = PlaybackSession(engine: () async => engine, opener: MediaOpener());
    addTearDown(() async {
      await session.dispose();
      controller.frameRevision.dispose();
    });
    await session.open(
      PlaybackRequest(
        site: SiteIds.bilibili,
        plan: PlaybackPlan.of(LivePlayUrlResolution.lines(const [LivePlayLine('https://example.invalid/live.flv')])),
      ),
    );
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: LiveVideoView(session: session),
      ),
    );
    expect(find.byKey(const ValueKey('standalone-mpv-placeholder')), findsOneWidget);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: LiveVideoView(session: session, standalonePlaceholder: (_) => const Text('custom-standalone-ui')),
      ),
    );
    expect(find.text('custom-standalone-ui'), findsOneWidget);
  });
}
