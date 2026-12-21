import 'dart:io';

import 'package:astra/client_data.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('portable copies carry their own data and never take over an install', () async {
    final parent = await Directory.systemTemp.createTemp('astra-portable-');
    addTearDown(() => parent.delete(recursive: true));
    final support = Directory('${parent.path}/support');
    var bundle = await Directory('${parent.path}/便携 100%').create();
    Future<ClientData> open() => ClientData.open(
      windowsBundle: bundle,
      support: () async => support,
    );

    final installed = await open();
    expect(installed.portable, isFalse);
    final marker = File('${bundle.path}/PureLive-Astra-Portable.txt');
    await marker.create();
    final copy = await open();
    expect(copy.portable, isTrue);
    await File('${copy.root.path}/bookmark').writeAsString('part 2');
    bundle = await bundle.rename('${parent.path}/moved');
    final moved = await open();
    expect(await File('${moved.root.path}/bookmark').readAsString(), 'part 2');
    expect(await File('${installed.root.path}/bookmark').exists(), isFalse);

    await File('${bundle.path}/.purelive-astra-install').create();
    final updated = await open();
    expect(updated.portable, isFalse);
    expect(updated.root.path, installed.root.path);
  });

  test('an inaccessible portable profile never opens the installed profile', () async {
    final bundle = await Directory.systemTemp.createTemp('astra-portable-');
    addTearDown(() => bundle.delete(recursive: true));
    await File('${bundle.path}/PureLive-Astra-Portable.txt').create();
    await File('${bundle.path}/UserData').create();
    await expectLater(
      ClientData.open(windowsBundle: bundle, support: () => fail('unexpected fallback')),
      throwsA(isA<FileSystemException>()),
    );
  });
}
