import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:path/path.dart' as p;

/// The desktop shell, the tray and the Linux package consume these as real
/// PNG files (nativeapi/GDI+ and `cp`), not through Flutter's image codecs.
void main() {
  test('the window and tray icons stay real PNG files', () {
    const expected = {
      'assets/icons/icon.png': (width: 512, height: 512),
      'assets/icons/tray_template.png': (width: 36, height: 36),
      'assets/icons/tray_recording.png': (width: 36, height: 36),
    };
    for (final MapEntry(key: path, value: size) in expected.entries) {
      final bytes = File(path).readAsBytesSync();
      expect(bytes.take(8).toList(), [
        0x89,
        0x50,
        0x4E,
        0x47,
        0x0D,
        0x0A,
        0x1A,
        0x0A,
      ], reason: '$path must be PNG, not WebP with a .png name');
      expect(_uint32(bytes, 16), size.width, reason: '$path width');
      expect(_uint32(bytes, 20), size.height, reason: '$path height');
      expect(bytes[25], 6, reason: '$path must keep its RGBA channel');
    }
  });

  test('the Windows app icon provides crisp multi-resolution taskbar entries with balanced optical fill', () {
    final bytes = File('windows/runner/resources/app_icon.ico').readAsBytesSync();
    expect(bytes.length, greaterThan(6), reason: 'app_icon.ico header');
    final reserved = _uint16Le(bytes, 0);
    final type = _uint16Le(bytes, 2);
    final count = _uint16Le(bytes, 4);
    expect(reserved, 0, reason: 'ICO reserved header field');
    expect(type, 1, reason: 'ICO type must be 1 (icon)');
    expect(count, greaterThanOrEqualTo(7), reason: 'app_icon.ico must include all standard Windows resolutions');

    final foundSizes = <int>{};
    for (var i = 0; i < count; i++) {
      final base = 6 + i * 16;
      expect(base + 16, lessThanOrEqualTo(bytes.length), reason: 'ICO directory entry $i');
      final width = bytes[base] == 0 ? 256 : bytes[base];
      final height = bytes[base + 1] == 0 ? 256 : bytes[base + 1];
      final bitCount = _uint16Le(bytes, base + 6);
      final dataSize = _uint32Le(bytes, base + 8);
      final dataOffset = _uint32Le(bytes, base + 12);
      expect(width, height, reason: 'ICO entry $i must be square');
      expect(bitCount, 32, reason: 'ICO entry ${width}x$height must be 32-bit RGBA/BGRA');
      expect(dataOffset + dataSize, lessThanOrEqualTo(bytes.length), reason: 'ICO entry ${width}x$height bounds');

      foundSizes.add(width);
      final payload = bytes.sublist(dataOffset, dataOffset + dataSize);
      final bounds = _icoEntryAlphaBounds(payload, expectedSize: width);
      final spanW = bounds.maxX - bounds.minX + 1;
      final spanH = bounds.maxY - bounds.minY + 1;
      final fillRatio = (spanW > spanH ? spanW : spanH) / width;
      expect(
        fillRatio,
        greaterThanOrEqualTo(0.85),
        reason: 'ICO entry ${width}x$height visual fill ${(fillRatio * 100).toStringAsFixed(1)}% is too small',
      );
      expect(
        fillRatio,
        lessThanOrEqualTo(0.98),
        reason: 'ICO entry ${width}x$height visual fill ${(fillRatio * 100).toStringAsFixed(1)}% clips the edge',
      );
    }

    expect(
      foundSizes,
      containsAll(const [16, 24, 32, 48, 64, 128, 256]),
      reason: 'Windows taskbar, Explorer, and Alt+Tab require multi-resolution ICO entries',
    );
  });

  test('the SOOP catalog references direct bundled files', () {
    final table = DanmakuEmoji.parseList(File('assets/emo/json/soop.json').readAsStringSync(), 'soop');
    expect(table, isNotEmpty);
    for (final emoji in table) {
      if (emoji.localFile.isEmpty) continue;
      expect(p.basename(emoji.localFile), emoji.localFile);
      expect(File(p.join('assets/emo/images/soop', emoji.localFile)).existsSync(), isTrue, reason: emoji.localFile);
    }
  });

  test('every emoji keeps the source animation frame count', () {
    final expected = (jsonDecode(File('test/fixtures/emo_frames.json').readAsStringSync()) as Map).cast<String, int>();
    var checked = 0;
    for (final file in Directory('assets/emo/images').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.gif')) continue;
      final relative = p.posix.joinAll(p.split(p.relative(file.path, from: 'assets')));
      final frames = _frames(file.readAsBytesSync());
      expect(expected[relative], isNotNull, reason: '$relative is missing from the fixture');
      expect(frames, expected[relative], reason: '$relative lost or added frames');
      checked++;
    }
    expect(checked, expected.length);
  });
}

int _uint32(Uint8List bytes, int offset) =>
    (bytes[offset] << 24) | (bytes[offset + 1] << 16) | (bytes[offset + 2] << 8) | bytes[offset + 3];

int _uint16Le(Uint8List bytes, int offset) => bytes[offset] | (bytes[offset + 1] << 8);

int _uint32Le(Uint8List bytes, int offset) =>
    bytes[offset] | (bytes[offset + 1] << 8) | (bytes[offset + 2] << 16) | (bytes[offset + 3] << 24);

({int minX, int minY, int maxX, int maxY}) _icoEntryAlphaBounds(Uint8List payload, {required int expectedSize}) {
  if (payload.length >= 8 &&
      payload[0] == 0x89 &&
      payload[1] == 0x50 &&
      payload[2] == 0x4E &&
      payload[3] == 0x47 &&
      payload[4] == 0x0D &&
      payload[5] == 0x0A &&
      payload[6] == 0x1A &&
      payload[7] == 0x0A) {
    return _pngRgbaAlphaBounds(payload, expectedSize: expectedSize);
  }
  return _dib32AlphaBounds(payload, expectedSize: expectedSize);
}

({int minX, int minY, int maxX, int maxY}) _dib32AlphaBounds(Uint8List payload, {required int expectedSize}) {
  expect(payload.length, greaterThanOrEqualTo(40), reason: 'BITMAPINFOHEADER size');
  final headerSize = _uint32Le(payload, 0);
  final width = _uint32Le(payload, 4);
  final height = _uint32Le(payload, 8);
  final bpp = _uint16Le(payload, 14);
  final compression = _uint32Le(payload, 16);
  expect(headerSize, 40);
  expect(width, expectedSize);
  expect(height, expectedSize * 2, reason: 'ICO DIB height stores XOR + AND mask');
  expect(bpp, 32);
  expect(compression, 0, reason: 'ICO DIB must be uncompressed BI_RGB');
  final pixelBytes = expectedSize * expectedSize * 4;
  expect(payload.length, greaterThanOrEqualTo(headerSize + pixelBytes));

  var minX = expectedSize;
  var minY = expectedSize;
  var maxX = -1;
  var maxY = -1;
  for (var y = 0; y < expectedSize; y++) {
    final rowOffset = headerSize + (expectedSize - 1 - y) * expectedSize * 4;
    for (var x = 0; x < expectedSize; x++) {
      final alpha = payload[rowOffset + x * 4 + 3];
      if (alpha > 0) {
        if (x < minX) minX = x;
        if (y < minY) minY = y;
        if (x > maxX) maxX = x;
        if (y > maxY) maxY = y;
      }
    }
  }
  expect(maxX, greaterThanOrEqualTo(minX), reason: 'DIB entry ${expectedSize}x$expectedSize has no opaque pixels');
  return (minX: minX, minY: minY, maxX: maxX, maxY: maxY);
}

({int minX, int minY, int maxX, int maxY}) _pngRgbaAlphaBounds(Uint8List payload, {required int expectedSize}) {
  final width = _uint32(payload, 16);
  final height = _uint32(payload, 20);
  final bitDepth = payload[24];
  final colorType = payload[25];
  expect(width, expectedSize);
  expect(height, expectedSize);
  expect(bitDepth, 8);
  expect(colorType, 6, reason: 'PNG ICO entry must be 8-bit RGBA');

  final idat = BytesBuilder(copy: false);
  var offset = 8;
  while (offset + 12 <= payload.length) {
    final length = _uint32(payload, offset);
    final chunkType = ascii.decode(payload.sublist(offset + 4, offset + 8));
    if (chunkType == 'IDAT') {
      idat.add(payload.sublist(offset + 8, offset + 8 + length));
    } else if (chunkType == 'IEND') {
      break;
    }
    offset += 12 + length;
  }

  final raw = Uint8List.fromList(zlib.decode(idat.takeBytes()));
  final stride = width * 4;
  expect(raw.length, height * (stride + 1));

  final prev = Uint8List(stride);
  final curr = Uint8List(stride);
  var minX = width;
  var minY = height;
  var maxX = -1;
  var maxY = -1;

  for (var y = 0; y < height; y++) {
    final rowStart = y * (stride + 1);
    final filter = raw[rowStart];
    for (var i = 0; i < stride; i++) {
      final rawByte = raw[rowStart + 1 + i];
      final a = i >= 4 ? curr[i - 4] : 0;
      final b = prev[i];
      final c = i >= 4 ? prev[i - 4] : 0;
      curr[i] = switch (filter) {
        0 => rawByte,
        1 => (rawByte + a) & 0xFF,
        2 => (rawByte + b) & 0xFF,
        3 => (rawByte + ((a + b) >> 1)) & 0xFF,
        4 => (rawByte + _paeth(a, b, c)) & 0xFF,
        _ => throw StateError('Unsupported PNG filter: $filter'),
      };
    }
    for (var x = 0; x < width; x++) {
      if (curr[x * 4 + 3] > 0) {
        if (x < minX) minX = x;
        if (y < minY) minY = y;
        if (x > maxX) maxX = x;
        if (y > maxY) maxY = y;
      }
    }
    prev.setAll(0, curr);
  }
  expect(maxX, greaterThanOrEqualTo(minX), reason: 'PNG entry ${expectedSize}x$expectedSize has no opaque pixels');
  return (minX: minX, minY: minY, maxX: maxX, maxY: maxY);
}

int _paeth(int a, int b, int c) {
  final p = a + b - c;
  final pa = (p - a).abs();
  final pb = (p - b).abs();
  final pc = (p - c).abs();
  if (pa <= pb && pa <= pc) return a;
  if (pb <= pc) return b;
  return c;
}

int _frames(Uint8List bytes) {
  if (bytes.length >= 12 &&
      ascii.decode(bytes.sublist(0, 4)) == 'RIFF' &&
      ascii.decode(bytes.sublist(8, 12)) == 'WEBP') {
    return _webpFrames(bytes);
  }
  if (ascii.decode(bytes.sublist(0, 6)) case final header when header.startsWith('GIF8')) {
    return _gifFrames(bytes);
  }
  fail('Unsupported animation format');
}

int _webpFrames(Uint8List bytes) {
  var frames = 0;
  var offset = 12;
  while (offset + 8 <= bytes.length) {
    final chunk = ascii.decode(bytes.sublist(offset, offset + 4));
    final size = bytes[offset + 4] | (bytes[offset + 5] << 8) | (bytes[offset + 6] << 16) | (bytes[offset + 7] << 24);
    if (chunk == 'ANMF') {
      frames++;
    }
    offset += 8 + size + (size & 1);
  }
  return frames == 0 ? 1 : frames;
}

int _gifFrames(Uint8List bytes) {
  var offset = 13;
  final packed = bytes[10];
  if (packed & 0x80 != 0) offset += 3 * (1 << ((packed & 0x07) + 1));
  var frames = 0;
  while (offset < bytes.length) {
    final marker = bytes[offset++];
    if (marker == 0x3B) break;
    if (marker == 0x21) {
      offset++; // extension label
      offset = _skipGifBlocks(bytes, offset);
      continue;
    }
    if (marker != 0x2C) break;
    final imagePacked = bytes[offset + 8];
    offset += 9; // left, top, width, height, packed
    if (imagePacked & 0x80 != 0) offset += 3 * (1 << ((imagePacked & 0x07) + 1));
    offset++; // LZW minimum code size
    offset = _skipGifBlocks(bytes, offset);
    frames++;
  }
  return frames;
}

int _skipGifBlocks(Uint8List bytes, int start) {
  var offset = start;
  while (offset < bytes.length) {
    final length = bytes[offset++];
    if (length == 0) return offset;
    offset += length;
  }
  return offset;
}
