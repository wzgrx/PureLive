import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:pure_live/app/desktop/tray.dart';

Future<({int width, int height, double bboxFillRatio, double maxSpanRatio})> _measurePngFill(String path) async {
  final bytes = File(path).readAsBytesSync();
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  final image = frame.image;
  final data = (await image.toByteData())!;
  final w = image.width;
  final h = image.height;
  var minX = w;
  var minY = h;
  var maxX = -1;
  var maxY = -1;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final alpha = data.getUint8((y * w + x) * 4 + 3);
      if (alpha > 8) {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }
  image.dispose();
  codec.dispose();
  final bw = maxX >= minX ? maxX - minX + 1 : 0;
  final bh = maxY >= minY ? maxY - minY + 1 : 0;
  return (width: w, height: h, bboxFillRatio: (bw * bh) / (w * h), maxSpanRatio: (bw > bh ? bw : bh) / w);
}

List<int> _parseIcoSizes(Uint8List bytes) {
  final view = ByteData.sublistView(bytes);
  final reserved = view.getUint16(0, Endian.little);
  final type = view.getUint16(2, Endian.little);
  final count = view.getUint16(4, Endian.little);
  expect(reserved, 0);
  expect(type, 1);
  final sizes = <int>[];
  for (var i = 0; i < count; i++) {
    final off = 6 + i * 16;
    final w = view.getUint8(off);
    final h = view.getUint8(off + 1);
    final dim = w == 0 ? 256 : w;
    expect(h == 0 ? 256 : h, dim);
    sizes.add(dim);
  }
  return sizes;
}

void main() {
  testWidgets('#359: Windows tray icons are full-bleed (>= 85% non-transparent fill) and contain all standard sizes', (
    tester,
  ) async {
    final mainIcon = (await tester.runAsync(() => _measurePngFill('assets/icons/icon.png')))!;
    final trayWin = (await tester.runAsync(() => _measurePngFill('assets/icons/tray_windows.png')))!;
    final trayRec = (await tester.runAsync(() => _measurePngFill('assets/icons/tray_recording.png')))!;

    expect(
      trayWin.bboxFillRatio,
      greaterThanOrEqualTo(0.85),
      reason: 'tray_windows.png must fill >= 85% of the icon canvas (was ${mainIcon.bboxFillRatio.toStringAsFixed(2)})',
    );
    expect(trayWin.bboxFillRatio, greaterThan(mainIcon.bboxFillRatio + 0.3));
    expect(trayWin.maxSpanRatio, greaterThanOrEqualTo(0.95));

    expect(
      trayRec.bboxFillRatio,
      greaterThanOrEqualTo(0.85),
      reason: 'tray_recording.png must also stay full-bleed (>= 85%)',
    );

    final icoBytes = File('assets/icons/tray_windows.ico').readAsBytesSync();
    expect(_parseIcoSizes(icoBytes), const [16, 20, 24, 32, 48, 64]);

    expect(trayIconAsset(mac: false, windows: true), 'assets/icons/tray_windows.png');
    expect(trayIconAsset(mac: true), 'assets/icons/tray_template.png');
    expect(trayIconAsset(mac: false), 'assets/icons/icon.png');

    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('assets/icons/tray_windows.ico'));
    expect(pubspec, contains('assets/icons/tray_windows.png'));
  });
}
