import 'dart:async';
import 'dart:convert';

import 'package:live_store/src/live_store.dart';
import 'package:live_store/src/secrets.dart';
import 'package:live_translate/live_translate.dart';

/// Device-local credential vault implementing [TranslationSecretStore] over [SecretStore].
///
/// All translation secrets live under `translation/*` refs which are strictly
/// excluded from [SecretStore.cookieSites] and `BackupService.exportAll` even
/// when `includeSensitiveData: true`.
final class SealedTranslationSecretStore implements TranslationSecretStore {
  /// Creates a translation secret store over a [SecretStore].
  new(this._secrets);

  final SecretStore _secrets;

  static const String _apiKeyPrefix = 'translation/api-key/';
  static const String _endpointPrefix = 'translation/endpoint/';
  static const String _companionRef = 'translation/companion';
  static final RegExp _validProviderId = RegExp(r'^[A-Za-z0-9._-]{1,64}$');

  static String _normalizeProviderId(String providerId) {
    final trimmed = providerId.trim().toLowerCase();
    if (!_validProviderId.hasMatch(trimmed)) {
      throw ArgumentError.value(providerId, 'providerId', 'Invalid provider identifier');
    }
    return trimmed;
  }

  @override
  Future<String?> readApiKey(String providerId) async {
    final value = _secrets.read('$_apiKeyPrefix${_normalizeProviderId(providerId)}');
    return value == null || value.isEmpty ? null : value;
  }

  @override
  Future<void> writeApiKey(String providerId, String value) async {
    final cleaned = value.trim();
    if (cleaned.isEmpty) {
      await deleteApiKey(providerId);
      return;
    }
    await _secrets.write('$_apiKeyPrefix${_normalizeProviderId(providerId)}', cleaned);
  }

  @override
  Future<void> deleteApiKey(String providerId) =>
      _secrets.write('$_apiKeyPrefix${_normalizeProviderId(providerId)}', null);

  @override
  Future<String?> readCustomEndpoint(String providerId) async {
    final value = _secrets.read('$_endpointPrefix${_normalizeProviderId(providerId)}');
    return value == null || value.isEmpty ? null : value;
  }

  @override
  Future<void> writeCustomEndpoint(String providerId, String value) async {
    final cleaned = value.trim();
    if (cleaned.isEmpty) {
      await deleteCustomEndpoint(providerId);
      return;
    }
    final uri = Uri.tryParse(cleaned);
    if (uri == null || (!uri.isScheme('http') && !uri.isScheme('https')) || uri.host.isEmpty) {
      throw ArgumentError.value(value, 'value', 'Custom translation endpoint must be an http/https URI');
    }
    await _secrets.write('$_endpointPrefix${_normalizeProviderId(providerId)}', cleaned);
  }

  @override
  Future<void> deleteCustomEndpoint(String providerId) =>
      _secrets.write('$_endpointPrefix${_normalizeProviderId(providerId)}', null);

  @override
  Future<({String host, String token, String tlsFingerprint})?> readCompanionCredentials() async {
    final raw = _secrets.read(_companionRef);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, Object?>) return null;
      final host = decoded['host'] is String ? (decoded['host']! as String).trim() : '';
      final token = decoded['token'] is String ? (decoded['token']! as String).trim() : '';
      final fp = decoded['tlsFingerprint'] is String ? (decoded['tlsFingerprint']! as String).trim() : '';
      if (host.isEmpty && token.isEmpty) return null;
      return (host: host, token: token, tlsFingerprint: fp);
    } on Object {
      return null;
    }
  }

  @override
  Future<void> writeCompanionCredentials({
    required String host,
    required String token,
    String tlsFingerprint = '',
  }) async {
    final cleanHost = host.trim();
    final cleanToken = token.trim();
    final cleanFp = tlsFingerprint.trim();
    if (cleanHost.isNotEmpty) {
      final uri = Uri.tryParse(cleanHost);
      if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
        throw ArgumentError.value(host, 'host', 'Expected an HTTP(S) URL with a host');
      }
    }
    final norm = normalizeTlsFingerprint(cleanFp);
    if (cleanFp.isNotEmpty && !RegExp(r'^[0-9a-f]{64}$').hasMatch(norm)) {
      throw ArgumentError.value(tlsFingerprint, 'tlsFingerprint', 'Expected a SHA-256 fingerprint');
    }
    if (cleanHost.isEmpty && cleanToken.isEmpty) {
      await clearCompanionCredentials();
      return;
    }
    final payload = jsonEncode({'host': cleanHost, 'token': cleanToken, 'tlsFingerprint': norm});
    await _secrets.write(_companionRef, payload);
  }

  @override
  Future<void> clearCompanionCredentials() => _secrets.write(_companionRef, null);

  @override
  String maskSecret(String secret) {
    final trimmed = secret.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.length <= 6) return '••••';
    final prefixLen = trimmed.startsWith('sk-') ? 3 : 2;
    return '${trimmed.substring(0, prefixLen)}••••${trimmed.substring(trimmed.length - 4)}';
  }

  /// Redacts known credentials and secret patterns before optional length truncation.
  String redactDiagnostics(String raw, {Iterable<String> extraSecrets = const [], int? maxLength}) {
    var clean = TranslationSyncIsolation.redactDiagnostic(raw);
    for (final secret in extraSecrets) {
      final trimmed = secret.trim();
      if (trimmed.length >= 4) {
        clean = clean.replaceAll(trimmed, '[REDACTED]');
      }
    }
    if (maxLength != null && maxLength > 0 && clean.length > maxLength) {
      return clean.substring(0, maxLength);
    }
    return clean;
  }
}

/// Persistent portable preference & local secret façade for live translation.
///
/// Stored in [MetaStore] (`translation.preferences.v1`) so existing SQLite
/// schemas and migrations stay 100% compatible with zero schema bump.
final class TranslationStore {
  /// Creates a translation store backed by [MetaStore] and [SecretStore].
  new(this._meta, SecretStore secretStore) : secrets = SealedTranslationSecretStore(secretStore);

  /// Backup section key for portable translation preferences and glossary.
  static const String backupSection = 'translation';

  /// Internal [MetaStore] key storing JSON-encoded portable preferences.
  static const String metaKey = 'translation.preferences.v1';

  final MetaStore _meta;

  /// Device-local sealed translation credential store (never synced).
  final SealedTranslationSecretStore secrets;

  final StreamController<TranslationPreferences> _changes = StreamController<TranslationPreferences>.broadcast();
  TranslationPreferences? _cached;
  int _writeRevision = 0;

  /// Advances on writes, so an aborted restore only reloads a cache it changed.
  int get writeRevision => _writeRevision;

  /// Broadcast stream emitting updated [TranslationPreferences].
  Stream<TranslationPreferences> get changes => _changes.stream;

  /// Whether translation preferences have been explicitly persisted at least once.
  Future<bool> hasStoredPreferences() async => (await _meta.get(metaKey)) != null;

  /// Loads current [TranslationPreferences], defaulting to strictly OFF when absent.
  Future<TranslationPreferences> load() async {
    if (_cached case final cached?) return cached;
    final raw = await _meta.get(metaKey);
    if (raw == null || raw.isEmpty) {
      return _cached = const TranslationPreferences();
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is TranslationJson) {
        return _cached = TranslationPreferences.fromPortableJson(decoded);
      }
    } on Object {
      // Corrupted metadata falls back cleanly to safe OFF defaults.
    }
    return _cached = const TranslationPreferences();
  }

  /// Persists [preferences] in portable sanitized form and notifies listeners.
  Future<void> save(TranslationPreferences preferences) async {
    final sanitized = TranslationSyncIsolation.sanitizeTranslationSection(preferences.toPortableJson());
    final normalized = TranslationPreferences.fromPortableJson(sanitized);
    await _meta.set(metaKey, jsonEncode(normalized.toPortableJson()));
    _writeRevision++;
    _cached = normalized;
    if (!_changes.isClosed) {
      _changes.add(normalized);
    }
  }

  /// Reloads preferences from storage (for multi-window external sync).
  Future<TranslationPreferences> reload() async {
    _cached = null;
    final loaded = await load();
    if (!_changes.isClosed) {
      _changes.add(loaded);
    }
    return loaded;
  }

  /// Exports only the 2 portable translation categories through [TranslationSyncIsolation].
  Future<TranslationJson> exportPortableBackup() async {
    final current = await load();
    return TranslationSyncIsolation.sanitizeTranslationSection(current.toPortableJson());
  }

  /// Imports portable translation preferences & glossary after strict 7-category sanitization.
  Future<void> restorePortableBackup(TranslationJson raw) async {
    final sanitized = TranslationSyncIsolation.sanitizeTranslationSection(raw);
    if (sanitized.isEmpty) return;
    final restored = TranslationPreferences.fromPortableJson(sanitized);
    await save(restored);
  }

  /// Extracts and sanitizes translation preferences from a backup root [json],
  /// supporting both the `translation` section and legacy flat `translation*` keys.
  static TranslationJson? inBackup(Map<String, Object?> json) {
    final merged = <String, Object?>{};
    final section = json[backupSection];
    if (section is Map) {
      for (final entry in section.entries) {
        if (entry.key is String) {
          merged[entry.key as String] = entry.value;
        }
      }
    }
    for (final entry in json.entries) {
      if (entry.key.startsWith('translation') && entry.key != backupSection) {
        merged.putIfAbsent(entry.key, () => entry.value);
      }
    }
    if (merged.isEmpty) return null;
    final sanitized = TranslationSyncIsolation.sanitizeTranslationSection(merged);
    return sanitized.isEmpty ? null : sanitized;
  }

  /// Sanitizes an arbitrary WebDAV or LAN transfer payload against all 7 isolation categories.
  static Map<String, Object?> sanitizeExternalTransfer(
    Map<String, Object?> payload, {
    required bool forExport,
    bool includeSensitiveBackup = false,
  }) => forExport
      ? TranslationSyncIsolation.sanitizeForExport(payload, includeSensitiveBackup: includeSensitiveBackup)
      : TranslationSyncIsolation.sanitizeForImport(payload);

  /// Closes the change stream.
  Future<void> close() => _changes.close();
}
