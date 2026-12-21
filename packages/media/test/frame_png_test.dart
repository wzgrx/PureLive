import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:astra_media/frame_png.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

class _Frames implements Player {
  @override
  final state = const PlayerState(videoParams: VideoParams(w: 6, h: 4, dw: 6, dh: 4));
  final png = Uint8List.fromList([1, 2, 3]);
  final pixels = Uint8List(32 * 4);
  final formats = <String?>[];

  @override
  Future<Uint8List?> screenshot({String? format = 'image/jpeg', bool includeLibassSubtitles = false}) async {
    formats.add(format);
    return format == null ? pixels : png;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('a scaled poster ignores row and alpha padding and leaves manual PNGs alone', () async {
    final source = _Frames();
    // Six BGR0 pixels in each eight-pixel row. Bright green marks the padding.
    for (var y = 0; y < 4; y++) {
      for (var x = 0; x < 8; x++) {
        final start = y * 32 + x * 4;
        source.pixels[start + (x >= 6 ? 1 : y < 2 ? 2 : 0)] = 255;
      }
    }
    final png = await captureMpvFrame(source, () => true, maxEdge: 3);
    final codec = await ui.instantiateImageCodec(png!);
    addTearDown(codec.dispose);
    final image = (await codec.getNextFrame()).image;
    addTearDown(image.dispose);
    expect((image.width, image.height), (3, 2));
    final data = await image.toByteData();
    expect(Uint8List.sublistView(data!), [
      for (var i = 0; i < 3; i++) ...[255, 0, 0, 255],
      for (var i = 0; i < 3; i++) ...[0, 0, 255, 255],
    ]);
    expect(await captureMpvFrame(source, () => true), same(source.png));
    expect(source.formats, [null, 'image/png']);
    expect(validFrameStride(6, 4, 127), isFalse);
    expect(validFrameStride(6, 4, 16 * 4), isFalse);
  });
}
