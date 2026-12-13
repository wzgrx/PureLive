import 'dart:async';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Each decoder owns a texture. Android is authoritative for readiness:
/// allocation, stream metadata and audio progress do not count as video.
final class AndroidDecoder implements Decoder, Timeline, MediaCompletion, VideoGeometry {
  @override
  void Function() watchSize(void Function(int width,int height) changed) {
    final value = _size;
    void update() {
      if (_closed) return;
      final size = _size.value;
      if (!size.isEmpty) changed(size.width.round(),size.height.round());
    }
    value.addListener(update);
    update();
    return () => value.removeListener(update);
  }
  final _done = StreamController<void>.broadcast();
  @override
  Stream<void> get completed => _done.stream;
  @override
  Future<({Duration position, Duration length})> readPosition() async {
    if (_closed || _texture == null)
      return (position: Duration.zero, length: Duration.zero);
    final pair = await _port.invokeListMethod<int>('position', {
      'id': _texture,
    });
    return (
      position: Duration(milliseconds: pair?.first ?? 0),
      length: Duration(milliseconds: pair?.last ?? 0),
    );
  }

  @override
  Future<void> seek(Duration target) async {
    if (!_closed && _texture != null)
      await _port.invokeMethod<void>('seek', {
        'id': _texture,
        'ms': target.inMilliseconds,
      });
  }

  @override
  Future<void> rate(double value) async {
    if (!_closed && _texture != null)
      await _port.invokeMethod<void>('rate', {
        'id': _texture,
        'speed': value.clamp(.25, 4),
      });
  }

  AndroidDecoder({required this.hardware});
  final bool hardware;
  static const _port = MethodChannel('astra/media');
  static final _sessions = <int, AndroidDecoder>{};
  static void initialize() {
    _port.setMethodCallHandler((call) async {
      final data = call.arguments as Map;
      final instance = _sessions[data['id']];
      if (instance == null || instance._closed) return;
      final w = data['width'] as int, h = data['height'] as int;
      if (w > 1 && h > 1)
        instance._size.value = Size(w.toDouble(), h.toDouble());
      if (call.method == 'rendered' && !instance._ready.isCompleted)
        instance._ready.complete();
      if (call.method == 'completed') instance._done.add(null);
      if (call.method == 'failure') {
        final code = data['code'] as int;
        final kind = code >= 2000 && code < 3000
            ? Problem.transport
            : Problem.decoder;
        instance._failed.add(Failure(kind, '播放失败（$code），请重试或切换线路'));
      }
    });
  }

  int? _texture;
  bool _closed = false;
  final _ready = Completer<void>();
  final _size = ValueNotifier<Size>(Size.zero);
  final _failed = StreamController<Failure>.broadcast();
  @override
  Future<void> get rendered => _ready.future;
  @override
  Stream<Failure> get failures => _failed.stream;

  @override
  Future<void> open(Line line) async {
    final id = await _port.invokeMethod<int>('create', {'hardware': hardware});
    if (id == null) throw const Failure(Problem.decoder, '输出表面创建失败');
    if (_closed) {
      await _port.invokeMethod<void>('close', {'id': id});
      return;
    }
    _texture = id;
    _sessions[id] = this;
    if (_volume != 100) await volume(_volume);
    if (_closed) return;
    await _port.invokeMethod<void>('open', {
      'id': id,
      'uri': line.uri.toString(),
      'headers': line.headers,
      'audioOnly': line.audioOnly,
      'hls':
          line.label == 'hls' ||
          line.uri.path.toLowerCase().endsWith('.m3u8') ||
          {'ts', 'fmp4'}.contains(line.label),
    });
  }

  @override
  Future<void> pause(bool paused) =>
      _port.invokeMethod<void>('pause', {'id': _texture, 'paused': paused});
  double _volume = 100;
  @override
  Future<void> volume(double percent) async {
    _volume = percent;
    if (_texture != null && !_closed)
      await _port.invokeMethod<void>('volume', {
        'id': _texture,
        'value': percent,
      });
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final id = _texture;
    if (id != null) _sessions.remove(id);
    if (!_ready.isCompleted) _ready.complete();
    await _done.close();
    await _failed.close();
    if (id != null) await _port.invokeMethod<void>('close', {'id': id});
    _size.dispose();
  }

  Widget display({BoxFit fit = BoxFit.contain}) => ValueListenableBuilder(
    valueListenable: _size,
    builder: (_, size, child) {
      if (_texture == null || size.isEmpty || _closed)
        return const SizedBox.expand();
      return ClipRect(
        child: FittedBox(
          fit: fit,
          child: SizedBox.fromSize(
            size: size,
            child: Texture(textureId: _texture!),
          ),
        ),
      );
    },
  );
}
