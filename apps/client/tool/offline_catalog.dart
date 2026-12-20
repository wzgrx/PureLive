// Run from apps/client. Redirect stdout to a private --dart-define-from-file
// JSON file only after checking the origin and license of each input model.
import 'dart:convert';
import 'dart:io';

import 'package:astra/offline_model_catalog.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:crypto/crypto.dart' show sha256;

Future<void> main(List<String> args) async {
  if (args.length != 2) {
    stderr.writeln('Usage: dart run tool/offline_catalog.dart MODEL_ROOT HTTPS_BASE/');
    exitCode = 64;
    return;
  }
  final root = Directory(args.first);
  final models = <String, Object>{};
  await for (final item in root.list(followLinks: false)) {
    if (item is! Directory) continue;
    final id = item.uri.pathSegments.where((s) => s.isNotEmpty).last;
    final spec = OfflineModelCatalog.pureLiveAiModels
        .where((m) => m.modelId == id).firstOrNull;
    if (spec == null) throw FormatException('Unknown model directory: $id');
    final description = File.fromUri(item.uri.resolve('release.json'));
    final info = jsonDecode(await description.readAsString());
    if (info is! Map<String, dynamic>) throw FormatException(description.path);
    final files = <String, Object>{};
    var total = 0;
    for (final name in offlineModelFiles(spec.kind)) {
      final file = File.fromUri(item.uri.resolve(name));
      if (await FileSystemEntity.type(file.path, followLinks: false) !=
          FileSystemEntityType.file) throw FormatException(file.path);
      final bytes = await file.length();
      total += bytes;
      if (bytes == 0 || total > OfflineModelRelease.maxBytes) {
        throw FormatException('Empty or oversized model: $id');
      }
      files[name] = [bytes, (await sha256.bind(file.openRead()).single).toString()];
    }
    models[id] = {
      for (final key in ['version', 'runtime', 'license', 'languages', 'targets'])
        key: info[key],
      'files': files,
    };
  }
  final catalog = jsonEncode({
    'schema': 1, 'base': args.last,
    'models': {for (final id in (models.keys.toList()..sort())) id: models[id]},
  });
  final verified = OfflineModelRelease.parse(catalog);
  for (final entry in verified.values) {
    stderr.writeln('${entry.model.modelId}: ${entry.model.downloadBytes} bytes, ${entry.model.sha256}');
  }
  stdout.writeln(jsonEncode({'PURELIVE_FLAVOR': 'ai', OfflineModelRelease.define: catalog}));
}
