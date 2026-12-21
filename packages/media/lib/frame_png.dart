import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

/// media_kit's raw screenshot contains bytes only. Require stable, square
/// pixels. When the native geometry is uncertain, let the original PNG
/// encoder use the stride and rotation reported with the frame.
({int w, int h})? _shape(Player player) {
  final p = player.state.videoParams;
  final w = p.w, h = p.h;
  if (w == null || h == null || w < 1 || h < 1 ||
      w != p.dw || h != p.dh || (p.rotate ?? 0) != 0 ||
      w > 8192 || h > 8192 || w * h > 4096 * 2304) {
    return null;
  }
  return (w: w, h: h);
}

// mpv screenshot-raw defaults to BGR0. The fourth byte is padding, not
// transparency. Only touch the Dart-owned copy, off the playback isolate.
Uint8List _opaque(Uint8List pixels) {
  for (var i = 3; i < pixels.length; i += 4) {
    pixels[i] = 255;
  }
  return pixels;
}

Future<Uint8List?> captureMpvFrame(
  Player player,
  bool Function() current, {
  int? maxEdge,
}) async {
  final size = _shape(player);
  if (maxEdge != null && maxEdge > 0 && size != null &&
      math.max(size.w, size.h) > maxEdge) {
    try {
      final raw = await player.screenshot(format: null, includeLibassSubtitles: false);
      if (!current()) return null;
      // The raw buffer includes any row padding. Only accept complete rows
      // with a conventional alignment, never reinterpret a cropped surface.
      if (raw != null && _shape(player) == size &&
          validFrameStride(size.w, size.h, raw.length)) {
        final pixels = await compute(_opaque, raw);
        if (!current()) return null;
        final image = await _encode(pixels, size.w, size.h, current, maxEdge);
        if (image != null || !current()) return image;
      }
    } on Exception {
      // A backend may only support encoded screenshots.
    }
  }
  if (!current()) return null;
  return player.screenshot(format: 'image/png', includeLibassSubtitles: false);
}

@visibleForTesting
bool validFrameStride(int width, int height, int length) {
  if (width <= 0 || height <= 0 || length % height != 0) return false;
  final stride = length ~/ height;
  final row = 4 * width;
  if (stride == row) return true;
  return const [16, 32, 64, 128, 256].any(
    (alignment) => stride == ((row + alignment - 1) ~/ alignment) * alignment,
  );
}

Future<Uint8List?> _encode(
  Uint8List pixels, int width, int height, bool Function() current, int maxEdge,
) async {
  final scale = maxEdge / math.max(width, height);
  final buffer = await ui.ImmutableBuffer.fromUint8List(pixels);
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  ui.Image? image;
  try {
    if (!current()) return null;
    descriptor = ui.ImageDescriptor.raw(buffer, width: width, height: height,
        rowBytes: pixels.length ~/ height, pixelFormat: ui.PixelFormat.bgra8888);
    codec = await descriptor.instantiateCodec(
      targetWidth: math.max(1, (width * scale).round()),
      targetHeight: math.max(1, (height * scale).round()),
    );
    if (!current()) return null;
    image = (await codec.getNextFrame()).image;
    if (!current()) return null;
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    return png == null ? null : Uint8List.sublistView(png);
  } finally {
    image?.dispose();
    codec?.dispose();
    descriptor?.dispose();
    buffer.dispose();
  }
}
