import 'package:meta/meta.dart';

/// Proxy transport protocol supported by PureLive subscription parsers.
enum ProxyProtocol {
  /// VLESS (XTLS-Vision / REALITY / WS / gRPC).
  vless,

  /// VMess (AEAD / WS / gRPC / TLS).
  vmess,

  /// Trojan (TLS / REALITY / WS / gRPC).
  trojan,

  /// Shadowsocks (SIP002 / AEAD / AEAD-2022).
  shadowsocks,

  /// Hysteria2 (`hysteria2://` / `hy2://`).
  hysteria2,

  /// TUIC v5 (`tuic://`).
  tuic,

  /// WireGuard userspace outbound (`wireguard://` / `wg://`).
  wireguard,

  /// HTTP / HTTPS CONNECT proxy.
  http,

  /// SOCKS5 proxy.
  socks5,
}

/// Weighting of latency and sustained throughput in live node selection.
enum NodeSelectionStrategy {
  /// Give latency and bandwidth equal weight.
  balanced,

  /// Favor short time to first byte.
  lowestLatency,

  /// Favor sustained download bandwidth.
  highestSpeed,
}

/// Global routing mode stored in user preferences.
enum ProxyRoutingMode {
  /// Legacy manual global/playback proxy settings (`enableAppProxy` / `enableProxy`).
  manual,

  /// Imported subscription + smart per-platform auto-best-node routing.
  subscription,

  /// Direct bridge to an installed local client (v2rayNG / Clash / Mihomo / sing-box).
  localBridge,

  /// Follow the operating system's HTTP proxy.
  system,
}

/// Per-platform routing override chosen by the user.
enum SiteRouteMode {
  /// Follow `SiteRoutingDefaults` (domestic direct, overseas auto-best proxy).
  auto,

  /// Always bypass proxy and connect directly.
  direct,

  /// Always route through the best available proxy node.
  proxyAuto,

  /// Route through the fastest node matching [SiteProxyRule.preferredRegion].
  pinnedRegion,

  /// Route through the specific node [SiteProxyRule.pinnedNodeId].
  pinnedNode,
}

/// Execution backend kind implementing `ProxyCoreDriver`.
enum ProxyDriverKind {
  /// Local single-port HTTP relay (e.g. v2rayNG `127.0.0.1:10809` or Clash `7897`).
  localRelay,

  /// External Clash / Mihomo / sing-box REST controller API (`127.0.0.1:9090`).
  clashApiBridge,

  /// Embedded loopback-only sing-box core (no TUN / no VpnService).
  singBoxLoopback,

  /// HTTP proxy supplied by the operating system.
  systemProxy,
}

/// Detected wire format of a subscription payload.
enum SubscriptionFormat {
  /// Base64-encoded newline-separated share URIs (v2rayN / v2rayNG).
  v2rayBase64,

  /// Clash / Mihomo YAML profile with `proxies:`.
  clashYaml,

  /// sing-box JSON configuration with `outbounds:`.
  singBoxJson,

  /// SIP008 Shadowsocks JSON with `servers:`.
  sip008Json,

  /// Plaintext newline-separated share URIs.
  uriList,

  /// Unrecognized format.
  unknown,
}

/// Traffic quota and expiry metadata parsed from `Subscription-Userinfo`.
@immutable
final class SubscriptionUserInfo {
  /// Creates subscription usage metadata.
  const new({this.uploadBytes = 0, this.downloadBytes = 0, this.totalBytes = 0, this.expireEpochSeconds});

  /// Restores metadata from a JSON map.
  factory fromJson(Map<String, Object?> json) => SubscriptionUserInfo(
    uploadBytes: (json['uploadBytes'] as num?)?.toInt() ?? 0,
    downloadBytes: (json['downloadBytes'] as num?)?.toInt() ?? 0,
    totalBytes: (json['totalBytes'] as num?)?.toInt() ?? 0,
    expireEpochSeconds: (json['expireEpochSeconds'] as num?)?.toInt(),
  );

  /// Uploaded bytes reported by provider.
  final int uploadBytes;

  /// Downloaded bytes reported by provider.
  final int downloadBytes;

  /// Total quota in bytes (`0` when unlimited or unreported).
  final int totalBytes;

  /// Unix epoch seconds when the subscription expires, if reported.
  final int? expireEpochSeconds;

  /// Combined consumed bytes.
  int get usedBytes => uploadBytes + downloadBytes;

  /// Remaining quota in bytes (`0` when exhausted or total is unset).
  int get remainingBytes => totalBytes <= 0 ? 0 : (totalBytes - usedBytes).clamp(0, totalBytes);

  /// Fractional consumption ratio in `[0.0, 1.0]`.
  double get usageRatio => totalBytes <= 0 ? 0 : (usedBytes / totalBytes).clamp(0.0, 1.0);

  /// Expiration timestamp in UTC, if present.
  DateTime? get expireAt => expireEpochSeconds == null || expireEpochSeconds! <= 0
      ? null
      : DateTime.fromMillisecondsSinceEpoch(expireEpochSeconds! * 1000, isUtc: true);

  /// Whether the subscription has expired relative to [now].
  bool isExpired([DateTime? now]) {
    final exp = expireAt;
    if (exp == null) return false;
    return (now ?? DateTime.now().toUtc()).isAfter(exp);
  }

  /// Serializes metadata to a JSON map.
  Map<String, Object?> toJson() => {
    'uploadBytes': uploadBytes,
    'downloadBytes': downloadBytes,
    'totalBytes': totalBytes,
    if (expireEpochSeconds != null) 'expireEpochSeconds': expireEpochSeconds,
  };
}

/// Canonical immutable proxy node parsed from any supported subscription format.
///
/// Sensitive values in [credentials] are intentionally excluded from [toString]
/// and non-secret summaries so keys and passwords never leak into logs.
@immutable
final class ProxyNode {
  /// Creates a canonical proxy node.
  const new({
    required this.id,
    required this.name,
    required this.protocol,
    required this.server,
    required this.port,
    this.regionCode = 'OTHER',
    this.subscriptionId = '',
    this.tls = false,
    this.sni,
    this.allowInsecure = false,
    this.network = 'tcp',
    this.path,
    this.hostHeader,
    this.alpn = const [],
    this.fingerprint,
    this.realityPublicKey,
    this.realityShortId,
    this.flow,
    this.cipher,
    this.credentials = const {},
    this.clashProxyName,
  });

  /// Restores a node from a JSON map (without raw secrets unless provided).
  factory fromJson(Map<String, Object?> json) => ProxyNode(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? '',
    protocol: ProxyProtocol.values.firstWhere((p) => p.name == json['protocol'], orElse: () => ProxyProtocol.http),
    server: json['server'] as String? ?? '',
    port: (json['port'] as num?)?.toInt() ?? 0,
    regionCode: json['regionCode'] as String? ?? 'OTHER',
    subscriptionId: json['subscriptionId'] as String? ?? '',
    tls: json['tls'] as bool? ?? false,
    sni: json['sni'] as String?,
    allowInsecure: json['allowInsecure'] as bool? ?? false,
    network: json['network'] as String? ?? 'tcp',
    path: json['path'] as String?,
    hostHeader: json['hostHeader'] as String?,
    alpn: (json['alpn'] as List<Object?>?)?.whereType<String>().toList() ?? const [],
    fingerprint: json['fingerprint'] as String?,
    realityPublicKey: json['realityPublicKey'] as String?,
    realityShortId: json['realityShortId'] as String?,
    flow: json['flow'] as String?,
    cipher: json['cipher'] as String?,
    credentials:
        (json['credentials'] as Map<Object?, Object?>?)?.map((k, v) => MapEntry(k.toString(), v?.toString() ?? '')) ??
        const {},
    clashProxyName: json['clashProxyName'] as String?,
  );

  /// Deterministic 16-char SHA-256 hex identity preserved across subscription refreshes.
  final String id;

  /// Human-readable display label.
  final String name;

  /// Protocol type.
  final ProxyProtocol protocol;

  /// Target server hostname or IP address.
  final String server;

  /// Target server port (`1..65535`).
  final int port;

  /// Two-letter ISO region code (`JP`, `KR`, `SG`, `TW`, `HK`, `US`, ...) or `OTHER`.
  final String regionCode;

  /// Owning subscription id (empty for local bridge / manually pasted nodes).
  final String subscriptionId;

  /// Whether TLS / REALITY transport security is enabled.
  final bool tls;

  /// Optional TLS Server Name Indication.
  final String? sni;

  /// Whether certificate verification is skipped.
  final bool allowInsecure;

  /// Underlying transport (`tcp`, `ws`, `grpc`, `httpupgrade`, `quic`, `udp`).
  final String network;

  /// Optional WS/HTTP/gRPC path or serviceName.
  final String? path;

  /// Optional HTTP Host header for WS/HTTP transports.
  final String? hostHeader;

  /// Optional ALPN list.
  final List<String> alpn;

  /// Optional uTLS client fingerprint (`chrome`, `firefox`, `safari`, ...).
  final String? fingerprint;

  /// Optional XTLS-REALITY public key.
  final String? realityPublicKey;

  /// Optional XTLS-REALITY short id.
  final String? realityShortId;

  /// Optional VLESS flow (e.g. `xtls-rprx-vision`).
  final String? flow;

  /// Optional cipher / encryption method.
  final String? cipher;

  /// Protocol secrets (`uuid`, `password`, `privateKey`, `obfsPassword`, etc.).
  final Map<String, String> credentials;

  /// Exact proxy tag inside a bridged Clash / Mihomo external controller.
  final String? clashProxyName;

  /// Short uppercase protocol badge suitable for compact UI pills.
  String get protocolBadge => switch (protocol) {
    ProxyProtocol.vless => realityPublicKey != null && realityPublicKey!.isNotEmpty ? 'REALITY' : 'VLESS',
    ProxyProtocol.vmess => 'VMess',
    ProxyProtocol.trojan => 'Trojan',
    ProxyProtocol.shadowsocks => 'SS',
    ProxyProtocol.hysteria2 => 'HY2',
    ProxyProtocol.tuic => 'TUIC',
    ProxyProtocol.wireguard => 'WG',
    ProxyProtocol.http => 'HTTP',
    ProxyProtocol.socks5 => 'SOCKS5',
  };

  /// Serializes node fields to JSON; omits [credentials] unless [includeSecrets] is true.
  Map<String, Object?> toJson({bool includeSecrets = false}) => {
    'id': id,
    'name': name,
    'protocol': protocol.name,
    'server': server,
    'port': port,
    'regionCode': regionCode,
    'subscriptionId': subscriptionId,
    'tls': tls,
    if (sni != null) 'sni': sni,
    'allowInsecure': allowInsecure,
    'network': network,
    if (path != null) 'path': path,
    if (hostHeader != null) 'hostHeader': hostHeader,
    if (alpn.isNotEmpty) 'alpn': alpn,
    if (fingerprint != null) 'fingerprint': fingerprint,
    if (realityPublicKey != null) 'realityPublicKey': realityPublicKey,
    if (realityShortId != null) 'realityShortId': realityShortId,
    if (flow != null) 'flow': flow,
    if (cipher != null) 'cipher': cipher,
    if (includeSecrets && credentials.isNotEmpty) 'credentials': credentials,
    if (clashProxyName != null) 'clashProxyName': clashProxyName,
  };

  @override
  String toString() => 'ProxyNode($id, $name, ${protocol.name}, $regionCode, $server:$port)';
}

/// Non-secret metadata for an imported subscription source.
@immutable
final class ProxySubscription {
  /// Creates subscription metadata.
  const new({
    required this.id,
    required this.name,
    required this.format,
    this.enabled = true,
    this.hasRemoteUrl = false,
    this.updatedAt,
    this.userInfo,
    this.announcements = const [],
    this.nodeCount = 0,
  });

  /// Restores subscription metadata from JSON.
  factory fromJson(Map<String, Object?> json) => ProxySubscription(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? '',
    format: SubscriptionFormat.values.firstWhere(
      (f) => f.name == json['format'],
      orElse: () => SubscriptionFormat.unknown,
    ),
    enabled: json['enabled'] as bool? ?? true,
    hasRemoteUrl: json['hasRemoteUrl'] as bool? ?? false,
    updatedAt: json['updatedAt'] is String ? DateTime.tryParse(json['updatedAt']! as String) : null,
    userInfo: json['userInfo'] is Map<Object?, Object?>
        ? SubscriptionUserInfo.fromJson(
            (json['userInfo']! as Map<Object?, Object?>).map((k, v) => MapEntry(k.toString(), v)),
          )
        : null,
    announcements: (json['announcements'] as List<Object?>?)?.whereType<String>().toList() ?? const [],
    nodeCount: (json['nodeCount'] as num?)?.toInt() ?? 0,
  );

  /// Stable local subscription identifier.
  final String id;

  /// Display title shown in Proxy Hub.
  final String name;

  /// Last detected payload format.
  final SubscriptionFormat format;

  /// Whether nodes from this subscription participate in selection.
  final bool enabled;

  /// Whether a remote refresh URL is stored in `SecretStore`.
  final bool hasRemoteUrl;

  /// Timestamp of last successful import or refresh.
  final DateTime? updatedAt;

  /// Optional provider usage / expiry metadata.
  final SubscriptionUserInfo? userInfo;

  /// Informational pseudo-nodes separated from real proxy nodes.
  final List<String> announcements;

  /// Count of valid proxy nodes parsed from this subscription.
  final int nodeCount;

  /// Returns a modified copy.
  ProxySubscription copyWith({
    String? name,
    SubscriptionFormat? format,
    bool? enabled,
    bool? hasRemoteUrl,
    DateTime? updatedAt,
    SubscriptionUserInfo? userInfo,
    List<String>? announcements,
    int? nodeCount,
  }) => ProxySubscription(
    id: id,
    name: name ?? this.name,
    format: format ?? this.format,
    enabled: enabled ?? this.enabled,
    hasRemoteUrl: hasRemoteUrl ?? this.hasRemoteUrl,
    updatedAt: updatedAt ?? this.updatedAt,
    userInfo: userInfo ?? this.userInfo,
    announcements: announcements ?? this.announcements,
    nodeCount: nodeCount ?? this.nodeCount,
  );

  /// Serializes non-secret metadata to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'format': format.name,
    'enabled': enabled,
    'hasRemoteUrl': hasRemoteUrl,
    if (updatedAt != null) 'updatedAt': updatedAt!.toUtc().toIso8601String(),
    if (userInfo != null) 'userInfo': userInfo!.toJson(),
    if (announcements.isNotEmpty) 'announcements': announcements,
    'nodeCount': nodeCount,
  };
}

/// Per-platform user routing override rule.
@immutable
final class SiteProxyRule {
  /// Creates a routing rule for [site].
  const new({required this.site, this.mode = SiteRouteMode.auto, this.preferredRegion, this.pinnedNodeId});

  /// Restores a rule from JSON.
  factory fromJson(Map<String, Object?> json) => SiteProxyRule(
    site: (json['site'] as String? ?? '').trim().toLowerCase(),
    mode: SiteRouteMode.values.firstWhere((m) => m.name == json['mode'], orElse: () => SiteRouteMode.auto),
    preferredRegion: json['preferredRegion'] as String?,
    pinnedNodeId: json['pinnedNodeId'] as String?,
  );

  /// Lowercase platform id (e.g. `twitch`, `niconico`, `bilibili`).
  final String site;

  /// Routing mode override.
  final SiteRouteMode mode;

  /// Optional preferred ISO region when [mode] is [SiteRouteMode.pinnedRegion].
  final String? preferredRegion;

  /// Optional pinned [ProxyNode.id] when [mode] is [SiteRouteMode.pinnedNode].
  final String? pinnedNodeId;

  /// Serializes this rule to JSON.
  Map<String, Object?> toJson() => {
    'site': site,
    'mode': mode.name,
    if (preferredRegion != null && preferredRegion!.isNotEmpty) 'preferredRegion': preferredRegion,
    if (pinnedNodeId != null && pinnedNodeId!.isNotEmpty) 'pinnedNodeId': pinnedNodeId,
  };
}

/// Outcome of probing a single [ProxyNode] globally or against a specific live site.
@immutable
final class NodeProbeResult {
  /// Creates a probe measurement.
  const new({
    required this.nodeId,
    required this.reachable,
    required this.probedAt,
    this.site,
    this.unlocked = true,
    this.ttfbMs,
    this.throughputMbps,
    this.httpStatus,
    this.error,
  });

  /// Probed node identifier.
  final String nodeId;

  /// Platform id when this was a Stage 2 site-specific unlock probe (`null` for Stage 1 generic 204).
  final String? site;

  /// Whether the node responded before timeout.
  final bool reachable;

  /// Whether the target live platform accepted the exit IP (not HTTP 403/451/429 blocked).
  final bool unlocked;

  /// Measured Time-To-First-Byte in milliseconds.
  final int? ttfbMs;

  /// Optional measured or observed sustained throughput in Mbps.
  final double? throughputMbps;

  /// HTTP status returned by the probe endpoint, if any.
  final int? httpStatus;

  /// Timestamp when this measurement was recorded.
  final DateTime probedAt;

  /// Short diagnostic summary on failure.
  final String? error;

  /// Enriches a latency probe without extending its lifetime.
  NodeProbeResult copyWith({double? throughputMbps}) => NodeProbeResult(
    nodeId: nodeId,
    site: site,
    reachable: reachable,
    unlocked: unlocked,
    ttfbMs: ttfbMs,
    throughputMbps: throughputMbps ?? this.throughputMbps,
    httpStatus: httpStatus,
    probedAt: probedAt,
    error: error,
  );

  /// Whether the node passed reachability and platform unlock checks.
  bool get isHealthy => reachable && unlocked && ttfbMs != null && ttfbMs! > 0;
}
