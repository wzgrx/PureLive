import 'dart:convert';
import 'dart:io';

import 'package:astra/offline_model_catalog.dart';
import 'package:astra/translation_host.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const id = 'streaming-zipformer-int8';
  const names = ['encoder.onnx', 'decoder.onnx', 'joiner.onnx', 'tokens.txt'];
  final files = {
    for (final key in names)
      key: [key.length, sha256.convert(utf8.encode(key)).toString()],
  };
  OfflineModelRelease release({
    String version = '1',
    String base = 'https://models.invalid/speech/',
    Map<String, Object>? entries,
  }) {
    final raw = jsonEncode({
      'schema': 1, 'base': base,
      'models': {
        id: {
          'version': version, 'runtime': 'sherpa-onnx', 'license': 'fixture',
          'languages': ['en'], 'targets': <String>[], 'files': entries ?? files,
        },
      },
    });
    return OfflineModelRelease.parse(raw)[id]!;
  }

  test('staging counts only missing bytes plus receipt space', () {
    const mib = 1024 * 1024;
    expect(modelStagingBytes(88 * mib, 56 * mib), 33 * mib);
    expect(modelStagingBytes(88 * mib, 88 * mib), mib);
    expect(modelStagingBytes(88 * mib, -1), 89 * mib);
  });

  test('cancelling a queued language preserves ownership and FIFO order', () async {
    final queue = OfflineInstallQueue();
    final first = OfflineModelTransfer();
    final second = OfflineModelTransfer();
    final third = OfflineModelTransfer();
    expect(await queue.acquire(first), isTrue);
    final pending = queue.acquire(second);
    final next = queue.acquire(third);
    queue.cancel(second);
    expect(await pending, isFalse);
    queue.release(second);
    expect(first.paused, isFalse);
    queue.release(first);
    expect(await next, isTrue);
    queue.cancel(third);
    queue.release(third);
    expect(await queue.acquire(third), isFalse);
  });

  test('only complete, build-pinned sets have an installable identity', () {
    expect(OfflineModelRelease.forBuild(TranslationBuildFlavor.standard), isEmpty);
    final first = release();
    expect(first.model.supportedSourceLanguages, ['en']);
    expect(first.model.downloadBytes, names.join().length);
    expect(release(base: 'https://mirror.invalid/').model.sha256, first.model.sha256);
    expect(release(version: '2').model.sha256, isNot(first.model.sha256));
    expect(() => release(base: 'http://models.invalid/'), throwsFormatException);
    expect(() => release(entries: {...files}..remove('tokens.txt')), throwsFormatException);
    expect(() => release(entries: {
      ...files, 'tokens.txt': [OfflineModelRelease.maxBytes, files['tokens.txt']!.last],
    }), throwsFormatException);
  });

  test('cached split downloads commit as a unit and survive a bad upgrade', () async {
    final root = await Directory.systemTemp.createTemp('astra-models-');
    addTearDown(() => root.delete(recursive: true));
    Future<OfflineModelBundle> stage(String version, {bool corrupt = false}) async {
      final pinned = release(version: version);
      final dir = Directory.fromUri(root.uri.resolve('pending-${pinned.model.sha256}/'));
      await dir.create();
      for (final name in names) {
        final body = corrupt && name == 'joiner.onnx' ? name.toUpperCase() : name;
        await File.fromUri(dir.uri.resolve(name)).writeAsString(body);
      }
      return OfflineModelBundle(root, pinned);
    }

    final v1 = await stage('1');
    expect(await v1.partialBytes(), names.join().length);
    expect(await v1.verifiedPaths(), isNull);
    expect(await v1.install(OfflineModelTransfer()..pause()), isFalse);
    expect(await v1.install(OfflineModelTransfer()), isTrue);
    expect(await v1.partialBytes(), 0);
    final paths = (await v1.verifiedPaths())!;
    expect(paths.keys, unorderedEquals(names));

    final blocked = await stage('trial');
    await expectLater(blocked.install(OfflineModelTransfer(), trial: (paths) async {
      expect(paths.keys, unorderedEquals(names));
      throw StateError('Incompatible graph');
    }), throwsStateError);
    expect(await blocked.verifiedPaths(), isNull);
    expect(await v1.verifiedPaths(), paths);
    final v2 = await stage('2', corrupt: true);
    expect(await v2.install(OfflineModelTransfer()), isFalse);
    expect(await v2.verifiedPaths(), isNull);
    await OfflineModelBundle.clearPartials(root);
    expect(await v2.partialBytes(), 0);
    expect(await v1.verifiedPaths(), paths);
    await File(paths['tokens.txt']!).writeAsString('TOKENS.TXT');
    expect(await v1.verifiedPaths(), isNull);
  });
}
