import 'dart:async';

import 'package:astra_contracts/astra_contracts.dart';

/// One start per decoder. Losing the foreground slot releases the caller
/// immediately, even if the native plugin still has a pending Future.
final class DecoderStart {
  final _stop = Completer<void>();
  Failure? _failure;
  bool get cancelled => _stop.isCompleted;

  void cancel([Failure? failure]) {
    if (cancelled) return;
    _failure = failure;
    _stop.complete();
  }

  Future<bool> run(Decoder decoder, Line line, {
    required Duration deadline,
    Future<void> Function()? audio,
    Future<Line> Function()? prepare,
  }) async {
    var reason = '播放器音量初始化超时';
    var kind=Problem.decoder;
    Future<void> open() async {
      if (cancelled) return;
      if (audio != null) await audio();
      if (cancelled) return;
      reason = '播放输入准备超时';
      // A playlist lookup has not yet touched the decoder. Retrying a
      // software decoder against the same stalled request spends a retry.
      kind=Problem.transport;
      final input = prepare == null ? line : await prepare();
      if (cancelled) return;
      kind=Problem.decoder;
      reason = '播放器打开超时';
      await decoder.open(input);
      if (cancelled) return;
      final audioOnly=input.audioOnly || decoder is FixedAudioOutput && decoder.videoDisabled;
      reason = audioOnly ? '未收到音频' : '未收到视频首帧';
      await decoder.rendered;
    }

    try {
      await Future.any<void>([open(), _stop.future]).timeout(deadline);
      if (_failure != null) throw _failure!;
      return !cancelled;
    } on TimeoutException {
      throw Failure(kind,reason + '，请重试或换线',playbackCode:PlaybackCode.openTimeout);
    } finally {
      cancel();
    }
  }
}
