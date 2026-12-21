import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:astra_adapters/recordings.dart';
import 'package:flutter_test/flutter_test.dart';

// One 44.1 kHz mono AAC programme generated from silence. The first
// transport packet carries 14 complete frames and 8 bytes of frame 15.
List<int> _packet(String hex) {
  final bytes = [
    for (var i = 0; i < hex.length; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ];
  return [...bytes, ...List.filled(188 - bytes.length, 255)];
}

void main() {
  test(
    'only the final short AAC PES can contribute its complete frames',
    () async {
      final root = await Directory.systemTemp.createTemp('astra-ts-stop-');
      addTearDown(() => root.delete(recursive: true));
      final archive = DiskArchive(
        root,
        packager: (_, _) async {
          throw UnsupportedError('no system remuxer');
        },
      );
      final audio = _packet(
        '47410030075000007b0c7e00000001c000b8808005210007d861'
        '${'fff15040017ffc01182007' * 14}fff15040017ffc01',
      );
      final data = [
        ..._packet('474000100000b00d0001c100000001f0002ab104b2'),
        ..._packet('475000100002b0120001c10000e100f0000fe100f000b69bc0d9'),
        ...audio,
      ];
      final source = File.fromUri(root.uri.resolve('100.ts'));
      await source.writeAsBytes(data);
      final clip = await archive.remux(await archive.info('100.ts'));
      final output = await File.fromUri(root.uri.resolve(clip.id))
          .readAsBytes();
      final table = latin1.decode(output).indexOf('stsz');
      expect(table, greaterThan(0));
      expect(ByteData.sublistView(output).getUint32(table + 12), 14);
      expect(await source.readAsBytes(), data);

      // Another PES starts with a valid continuity counter. This makes
      // the very same missing bytes a gap, not a user stop.
      final broken = File.fromUri(root.uri.resolve('101.ts'));
      await broken.writeAsBytes([
        ...data,
        ...([...audio]..[3] = 0x31),
      ]);
      await expectLater(
        archive.remux(await archive.info('101.ts')),
        throwsUnsupportedError,
      );
      expect(await File.fromUri(root.uri.resolve('101.mp4')).exists(), isFalse);
    },
  );
}
