import 'dart:convert';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:crypto/crypto.dart' show sha256;

/// Flat names shared by the publisher and the on-device installer. The network
/// never supplies a local path, an executable or a replacement trust root.
List<String> offlineModelFiles(OfflineModelKind kind) => switch (kind) {
  OfflineModelKind.vad => const ['silero_vad.onnx'],
  OfflineModelKind.streamingAsr => const [
    'encoder.onnx', 'decoder.onnx', 'joiner.onnx', 'tokens.txt',
  ],
  OfflineModelKind.textTranslation => const [
    'encoder_model_int8.onnx', 'decoder_model_int8.onnx',
    'source.spm', 'target.spm', 'vocab.json', 'config.json',
  ],
};

typedef OfflineArtifact = ({String name, int bytes, String digest});

final class OfflineModelRelease {
  const OfflineModelRelease._(this.model, this.files, this.receipt);

  final OfflineModelManifest model;
  final List<OfflineArtifact> files;
  final String receipt;

  static const define = 'PURELIVE_AI_CATALOG';
  static const maxBytes = 512 * 1024 * 1024;
  static final _hex = RegExp(r'^[0-9a-f]{64}$');
  static final _version = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._+-]{0,63}$');

  static Map<String, OfflineModelRelease> forBuild(TranslationBuildFlavor flavor) {
    if (flavor != TranslationBuildFlavor.pureLiveAi) return const {};
    return _embedded;
  }

  static final _embedded = _parseEmbedded();

  static Map<String, OfflineModelRelease> _parseEmbedded() {
    const raw = String.fromEnvironment(define);
    if (raw.isEmpty) return const {};
    try {
      return parse(raw);
    } on FormatException {
      // A malformed build may still play media. Leave downloads unavailable.
      return const {};
    }
  }

  static Map<String, OfflineModelRelease> parse(String raw) {
    if (raw.length > 32768) throw const FormatException('Catalog too large');
    final body = jsonDecode(raw);
    if (body is! Map<String, dynamic> || body['schema'] != 1 ||
        body['base'] is! String || body['models'] is! Map<String, dynamic>) {
      throw const FormatException('Bad catalog');
    }
    final models = body['models'] as Map<String, dynamic>;
    final base = Uri.tryParse(body['base'] as String);
    if (base == null || base.scheme != 'https' || base.host.isEmpty ||
        base.userInfo.isNotEmpty || base.hasFragment || base.hasQuery ||
        !base.path.endsWith('/') || models.isEmpty) {
      throw const FormatException('Expected a public HTTPS directory');
    }
    final result = <String, OfflineModelRelease>{};
    for (final spec in OfflineModelCatalog.pureLiveAiModels) {
      final id = spec.modelId;
      if (!models.containsKey(id)) continue;
      final entry = models[id];
      if (entry is! Map<String, dynamic>) throw FormatException(id);
      final version = entry['version'], runtime = entry['runtime'];
      final license = entry['license'], languages = entry['languages'];
      final targets = entry['targets'], assets = entry['files'];
      final names = offlineModelFiles(spec.kind);
      if (version is! String || !_version.hasMatch(version) ||
          runtime is! String || !_version.hasMatch(runtime) ||
          license is! String || license.trim().isEmpty || license.length > 96 ||
          languages is! List || languages.isEmpty ||
          !languages.every(spec.supportedSourceLanguages.contains) ||
          languages.toSet().length != languages.length ||
          targets is! List || targets.isEmpty != spec.supportedTargetLanguages.isEmpty ||
          !targets.every(spec.supportedTargetLanguages.contains) ||
          targets.toSet().length != targets.length ||
          // A bilingual graph has no target switch or script converter.
          (spec.kind == OfflineModelKind.textTranslation && targets.length != 1) ||
          assets is! Map<String, dynamic> || assets.length != names.length) {
        throw FormatException('Invalid metadata for $id');
      }
      final files = <OfflineArtifact>[];
      int bytes = 0;
      for (final name in names) {
        final meta = assets[name];
        if (meta case [final int size, final String digest]
            when size > 0 && size <= maxBytes - bytes && _hex.hasMatch(digest)) {
          files.add((name: name, bytes: size, digest: digest));
          bytes += size;
        } else {
          throw FormatException('Invalid $id/$name');
        }
      }
      // The bundle identity is independent of mirror location and JSON key order.
      final receipt = jsonEncode({
        'schema': 1, 'modelId': id, 'version': version, 'runtime': runtime,
        'languages': languages, 'targets': targets, 'license': license,
        'files': {for (final f in files) f.name: [f.bytes, f.digest]},
      });
      final model = OfflineModelManifest(
        modelId: id, displayName: spec.displayName, kind: spec.kind,
        version: version, runtimeVersion: runtime, license: license,
        supportedSourceLanguages: List.unmodifiable(languages.cast<String>()),
        supportedTargetLanguages: List.unmodifiable(targets.cast<String>()),
        downloadBytes: bytes, installedBytes: bytes,
        estimatedMemoryBytes: spec.estimatedMemoryBytes,
        minimumRamBytes: spec.minimumRamBytes,
        source: base.resolve('$id/').toString(),
        sha256: sha256.convert(utf8.encode(receipt)).toString(),
      );
      result[id] = OfflineModelRelease._(model, List.unmodifiable(files), receipt);
    }
    if (result.length != models.length) throw const FormatException('Unknown model');
    return Map.unmodifiable(result);
  }
}
