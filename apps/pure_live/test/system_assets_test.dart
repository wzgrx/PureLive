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
