import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:live_proxy/src/models/proxy_node.dart';

/// Infers ISO region codes, filters airport pseudo-nodes, and computes stable node IDs.
abstract final class NodeRegionClassifier {
  static final RegExp _noiseNamePattern = RegExp(
    r'(剩余流量|套餐到期|到期时间|过期时间|距离下次重置|官网|最新网址|备用网址|失联|续费|公告|通知|客服|群组|邀请|traffic|expire|remaining|reset\s*date|website)',
    caseSensitive: false,
  );

  static const Set<String> _invalidServers = {
    '',
    '0.0.0.0',
    '127.0.0.1',
    '::',
    '::1',
    'localhost',
    'example.com',
    'invalid',
  };

  static final List<(String, RegExp)> _regionMatchers = [
    (
      'JP',
      RegExp(
        r'(🇯🇵|日本|东京|大阪|埼玉|名古屋|福冈|tokyo|osaka|japan|\bjp\b|\bjp\d+\b|\btyo\b|\bnrt\b|\bkix\b)',
        caseSensitive: false,
      ),
    ),
    ('KR', RegExp(r'(🇰🇷|韩国|首尔|釜山|春川|korea|seoul|busan|\bkr\b|\bkr\d+\b|\bicn\b)', caseSensitive: false)),
    ('TW', RegExp(r'(🇹🇼|台湾|台北|台中|高雄|彰化|新北|taiwan|taipei|\btw\b|\btw\d+\b|\btpe\b)', caseSensitive: false)),
    ('HK', RegExp(r'(🇭🇰|香港|深港|沪港|广港|港日|港美|hong\s*kong|\bhk\b|\bhk\d+\b|\bhkg\b)', caseSensitive: false)),
    ('SG', RegExp(r'(🇸🇬|新加坡|狮城|singapore|\bsg\b|\bsg\d+\b|\bsin\b|\bsgp\b)', caseSensitive: false)),
    (
      'US',
      RegExp(
        r'(🇺🇸|美国|洛杉矶|圣何塞|硅谷|西雅图|纽约|芝加哥|达拉斯|弗吉尼亚|俄勒冈|united\s*states|america|los\s*angeles|san\s*jose|seattle|new\s*york|\bus\b|\bus\d+\b|\busa\b|\blax\b|\bsjc\b)',
        caseSensitive: false,
      ),
    ),
    (
      'GB',
      RegExp(r'(🇬🇧|英国|伦敦|united\s*kingdom|london|britain|\bgb\b|\buk\b|\buk\d+\b|\blhr\b)', caseSensitive: false),
    ),
    ('DE', RegExp(r'(🇩🇪|德国|法兰克福|柏林|germany|frankfurt|\bde\b|\bde\d+\b|\bfra\b)', caseSensitive: false)),
    ('AU', RegExp(r'(🇦🇺|澳大利亚|澳洲|悉尼|墨尔本|australia|sydney|\bau\b|\bau\d+\b|\bsyd\b)', caseSensitive: false)),
    ('CA', RegExp(r'(🇨🇦|加拿大|多伦多|温哥华|canada|toronto|vancouver|\bca\b|\bca\d+\b)', caseSensitive: false)),
    ('FR', RegExp(r'(🇫🇷|法国|巴黎|france|paris|\bfr\b|\bfr\d+\b|\bcdg\b)', caseSensitive: false)),
    ('NL', RegExp(r'(🇳🇱|荷兰|阿姆斯特丹|netherlands|amsterdam|\bnl\b|\bnl\d+\b|\bams\b)', caseSensitive: false)),
  ];

  /// Returns true when a parsed entry is an informational airport banner or invalid stub.
  static bool isNoisePseudoNode({
    required String name,
    required String server,
    required int port,
    bool allowLoopback = false,
  }) {
    final normalizedHost = server.trim().toLowerCase();
    if (port < 1 || port > 65535) return true;
    if (!allowLoopback && _invalidServers.contains(normalizedHost)) return true;
    if (normalizedHost.isEmpty) return true;
    if (_noiseNamePattern.hasMatch(name)) return true;
    return false;
  }

  /// Infers a 2-letter ISO region code from [name], or returns `OTHER`.
  static String inferRegion(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return 'OTHER';
    for (final (code, pattern) in _regionMatchers) {
      if (pattern.hasMatch(trimmed)) return code;
    }
    return 'OTHER';
  }

  /// Localized display label for an ISO region code.
  static String regionDisplayName(String code, {bool chinese = true}) => switch (code.toUpperCase()) {
    'JP' => chinese ? '日本' : 'Japan',
    'KR' => chinese ? '韩国' : 'Korea',
    'TW' => chinese ? '台湾' : 'Taiwan',
    'HK' => chinese ? '香港' : 'Hong Kong',
    'SG' => chinese ? '新加坡' : 'Singapore',
    'US' => chinese ? '美国' : 'United States',
    'GB' => chinese ? '英国' : 'United Kingdom',
    'DE' => chinese ? '德国' : 'Germany',
    'AU' => chinese ? '澳大利亚' : 'Australia',
    'CA' => chinese ? '加拿大' : 'Canada',
    'FR' => chinese ? '法国' : 'France',
    'NL' => chinese ? '荷兰' : 'Netherlands',
    _ => chinese ? '其他地区' : 'Other',
  };

  /// Deterministic 16-char SHA-256 node ID stable across subscription updates.
  static String computeNodeId({
    required ProxyProtocol protocol,
    required String server,
    required int port,
    String? sni,
    String? path,
    String? credentialSeed,
  }) {
    final payload = [
      protocol.name,
      server.trim().toLowerCase(),
      '$port',
      (sni ?? '').trim().toLowerCase(),
      (path ?? '').trim(),
      (credentialSeed ?? '').trim(),
    ].join('|');
    return sha256.convert(utf8.encode(payload)).toString().substring(0, 16);
  }
}
