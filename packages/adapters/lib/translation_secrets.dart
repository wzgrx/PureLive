part of 'astra_adapters.dart';

/// Platform-local secure credential store for real-time translation (R7).
///
/// Stores API keys, custom endpoints, and Companion pairing secrets exclusively
/// inside the device-local `device_secrets` SQLite table via [SealedStore]
/// (backed by the platform [SecretBoxStore]). None of these records are ever
/// written to portable `preferences` or exported to WebDAV / LAN exchange.
final class SealedTranslationSecretStore implements TranslationSecretStore {
  SealedTranslationSecretStore(this._vault);

  final SealedStore _vault;

  static final RegExp _validProviderId = RegExp(r'^[a-z0-9_.-]{1,64}$');
  static final RegExp _controlChars = RegExp(r'[\x00-\x1f\x7f]');
  static const String _apiKeyPrefix = 'translation/api-key/';
  static const String _endpointPrefix = 'translation/endpoint/';
  static const String _companionPurpose = 'translation/companion';

  static String _normalizeProviderId(String providerId) {
    final normalized = providerId.trim().toLowerCase();
    if (!_validProviderId.hasMatch(normalized)) {
      throw const FormatException('服务商标识格式无效');
    }
    return normalized;
  }

  static String _validateSecretValue(String value, {required String label}) {
    final trimmed = value.trim();
    if (trimmed.isEmpty ||
        trimmed.length > 4096 ||
        _controlChars.hasMatch(trimmed)) {
      throw FormatException('$label 格式无效');
    }
    return trimmed;
  }

  static String _validateEndpointUrl(String value, {required String label}) {
    final trimmed = value.trim();
    final uri = Uri.tryParse(trimmed);
    if (trimmed.isEmpty ||
        trimmed.length > 2048 ||
        _controlChars.hasMatch(trimmed) ||
        uri == null ||
        !const {'http', 'https'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.authority.contains('@') ||
        uri.hasFragment) {
      throw FormatException('$label 须为不含账号密码的 HTTP 或 HTTPS 地址');
    }
    return trimmed;
  }

  bool hasApiKey(String providerId) {
    final id = _normalizeProviderId(providerId);
    return _vault._store._db.select(
      'SELECT 1 FROM device_secrets WHERE purpose=?',
      ['$_apiKeyPrefix$id'],
    ).isNotEmpty;
  }

  bool hasCustomEndpoint(String providerId) {
    final id = _normalizeProviderId(providerId);
    return _vault._store._db.select(
      'SELECT 1 FROM device_secrets WHERE purpose=?',
      ['$_endpointPrefix$id'],
    ).isNotEmpty;
  }

  bool hasCompanionCredentials() => _vault._store._db.select(
    'SELECT 1 FROM device_secrets WHERE purpose=?',
    [_companionPurpose],
  ).isNotEmpty;

  @override
  Future<String?> readApiKey(String providerId) async {
    final id = _normalizeProviderId(providerId);
    return _vault.read('$_apiKeyPrefix$id');
  }

  @override
  Future<void> writeApiKey(String providerId, String value) async {
    final id = _normalizeProviderId(providerId);
    final secret = _validateSecretValue(value, label: 'API 密钥');
    await _vault.put('$_apiKeyPrefix$id', secret);
  }

  @override
  Future<void> deleteApiKey(String providerId) async {
    final id = _normalizeProviderId(providerId);
    _vault.remove('$_apiKeyPrefix$id');
  }

  @override
  Future<String?> readCustomEndpoint(String providerId) async {
    final id = _normalizeProviderId(providerId);
    return _vault.read('$_endpointPrefix$id');
  }

  @override
  Future<void> writeCustomEndpoint(String providerId, String value) async {
    final id = _normalizeProviderId(providerId);
    final endpoint = _validateEndpointUrl(value, label: '自定义服务地址');
    await _vault.put('$_endpointPrefix$id', endpoint);
  }

  @override
  Future<void> deleteCustomEndpoint(String providerId) async {
    final id = _normalizeProviderId(providerId);
    _vault.remove('$_endpointPrefix$id');
  }

  @override
  Future<({String host, String token, String tlsFingerprint})?>
  readCompanionCredentials() async {
    final raw = await _vault.read(_companionPurpose);
    if (raw == null || raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Json) return null;
    final host = decoded['host'];
    final token = decoded['token'];
    final fingerprint = decoded['tlsFingerprint'];
    if (host is! String || host.isEmpty || token is! String) return null;
    return (
      host: host,
      token: token,
      tlsFingerprint: fingerprint is String ? fingerprint : '',
    );
  }

  @override
  Future<void> writeCompanionCredentials({
    required String host,
    required String token,
    String tlsFingerprint = '',
  }) async {
    final cleanHost = _validateEndpointUrl(host, label: '局域网翻译主机地址');
    final cleanToken = token.trim();
    if (cleanToken.length > 4096 || _controlChars.hasMatch(cleanToken)) {
      throw const FormatException('配对令牌格式无效');
    }
    final cleanFingerprint = tlsFingerprint.trim();
    if (cleanFingerprint.length > 128 ||
        _controlChars.hasMatch(cleanFingerprint)) {
      throw const FormatException('TLS 证书指纹格式无效');
    }
    await _vault.put(
      _companionPurpose,
      jsonEncode({
        'host': cleanHost,
        'token': cleanToken,
        'tlsFingerprint': cleanFingerprint,
      }),
    );
  }

  @override
  Future<void> clearCompanionCredentials() async {
    _vault.remove(_companionPurpose);
  }

  @override
  String maskSecret(String secret) {
    final trimmed = secret.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('sk-') && trimmed.length >= 10) {
      return 'sk-••••${trimmed.substring(trimmed.length - 4)}';
    }
    if (trimmed.length >= 8) {
      return '${trimmed.substring(0, 2)}••••${trimmed.substring(trimmed.length - 4)}';
    }
    return '••••';
  }

  /// Redacts known secrets, tokens, headers, and Companion fingerprints from
  /// diagnostic logs and exported support bundles (P1-54: redacts BEFORE any
  /// truncation and preserves matched prefixes via `replaceAllMapped`).
  String redactDiagnostics(
    String input, {
    int? maxLength,
    Iterable<String> extraSecrets = const [],
  }) => _redactSensitiveDiagnostic(
    input,
    maxLength: maxLength,
    extraSecrets: extraSecrets,
  );
}
