import 'dart:async';
import 'dart:typed_data';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

class MpvDecoder implements Decoder, Timeline, MediaCompletion, VideoGeometry, VideoFrameReader, InputMeter {
  @override
  Future<double?> inputRate() async {
    final value=double.tryParse(await property('cache-speed'));
    return value!=null && value.isFinite && value>=0?value:null;
  }
  bool _snapshotting=false;
  @override
  Future<Uint8List?> frame() async {
    if (_snapshotting || _closed || _audio) return null;
    _snapshotting=true;
    try {
      final data=await player.screenshot(format:'image/png',includeLibassSubtitles:false);
      if (_closed) return null;
      return data;
    } finally { _snapshotting=false; }
  }
  @override
  void Function() watchSize(void Function(int width,int height) changed) {
    final value = controller.rect;
    void update() {
      if (_closed) return;
      final r = controller.rect.value;
      if (r != null && r.width > 1 && r.height > 1) changed(r.width.round(),r.height.round());
    }
    value.addListener(update);
    update();
    return () => value.removeListener(update);
  }
  @override
  Stream<void> get completed => player.stream.completed.where((v) => v).map<void>((_) {});
  @override
  Future<({Duration position, Duration length})> readPosition() async =>
      (position: player.state.position, length: player.state.duration);
  @override
  Future<void> seek(Duration target) => player.seek(target);
  @override
  Future<void> rate(double value) => player.setRate(value.clamp(.25, 4));
  static void initialize() => MediaKit.ensureInitialized();

  final Library? settings;
  MpvDecoder({bool hardware = true,this.settings}) {
    controller = VideoController(
      player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: hardware,
        hwdec: hardware ? (Platform.isAndroid ? null : 'auto-safe') : 'no',
      ),
    );
  }
  final Player player = Player(
    configuration: const PlayerConfiguration(
      protocolWhitelist: [
        'udp',
        'rtp',
        'tcp',
        'tls',
        'file',
        'http',
        'https',
        'crypto',
        'rtsp',
        'rtmp',
        'rtmps',
      ],
    ),
  );
  late final VideoController controller;
  bool _closed = false;
  bool _audio = false;
  @override
  Future<void> open(Line line) async {
    if (_closed) return;
    if (Platform.isAndroid && player.platform is NativePlayer) {
      final api = player.platform as NativePlayer;
      await api.setProperty('gpu-sw', 'yes');
    }
    final proxy=settings?.route(RouteScope.video,line.uri);
    if (proxy!=null) {
      final core=player.platform;
      if (core is! NativePlayer) throw const Failure(Problem.unsupported,'当前播放器不支持代理');
      await core.setProperty('http-proxy','http://'+proxy.authority);
    }
    if (_closed) return;
    _audio = line.audioOnly;
    await player.open(Media(line.uri.toString(), httpHeaders: line.headers));
  }

  @override
  Future<void> get rendered async {
    if (_audio) {
      while (!_closed) {
        if (player.state.playing &&
            player.state.position > Duration.zero &&
            (await property('audio-codec')).isNotEmpty)
          return;
        await Future<void>.delayed(const Duration(milliseconds: 80));
      }
      throw const Failure(Problem.cancelled, '播放已结束');
    }
    await controller.waitUntilFirstFrameRendered;
    // Some native backends initially report the 1x1 texture as a frame.
    // Require a populated video plane and give the widget a paint pass.
    var polls = 0;
    while (!_closed) {
      if (kDebugMode && polls++ % 40 == 0)
        debugPrint(
          'Astra plane: vo=' +
              await property('current-vo') +
              ' configured=' +
              await property('vo-configured') +
              ' audio=' +
              await property('current-ao') +
              ' hw=' +
              await property('hwdec-current') +
              ' frames=' +
              await property('estimated-frame-number'),
        );
      final rect = controller.rect.value;
      if (rect != null &&
          rect.width > 1 &&
          rect.height > 1 &&
          (player.state.width ?? 0) > 1 &&
          (player.state.height ?? 0) > 1 &&
          player.state.position > Duration.zero &&
          (!Platform.isAndroid ||
              (await property('current-vo') == 'gpu' &&
                  await property('vo-configured') == 'yes'))) {
        await WidgetsBinding.instance.endOfFrame;
        if (!_closed) return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 35));
    }
    throw const Failure(Problem.cancelled, '播放已结束');
  }

  Future<String> property(String key) async {
    final backend = player.platform;
    if (!_closed && backend is NativePlayer) {
      try {
        return await backend.getProperty(key);
      } catch (_) {}
    }
    return '';
  }

  @override
  Stream<Failure> get failures => player.stream.error
      .where((s) => s.isNotEmpty && !_closed)
      .map((_) => const Failure(Problem.decoder, '解码器未能播放此线路，试试其他线路或关闭硬解'));
  @override
  Future<void> pause(bool paused) => paused ? player.pause() : player.play();
  @override
  Future<void> volume(double percent) =>
      player.setVolume(percent.clamp(0, 150).toDouble());
  Widget display({BoxFit fit = BoxFit.contain}) => Video(
    key: ObjectKey(controller),
    controller: controller,
    controls: NoVideoControls,
    fit: fit,
    pauseUponEnteringBackgroundMode: false,
    resumeUponEnteringForegroundMode: false,
  );
  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await player.dispose();
  }
}
