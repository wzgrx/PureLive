import 'package:live_proxy/src/engine/site_routing_defaults.dart';
import 'package:live_proxy/src/models/proxy_node.dart';
import 'package:meta/meta.dart';

/// Mutable per-node reliability & playback telemetry record.
final class NodeHealthStats {
  /// Exponential moving average of probe/playback success in `[0.0, 1.0]`.
  double stabilityEma = 0.85;

  /// Latest observed or measured sustained download speed in Mbps.
  double? observedMbps;

  /// Consecutive failures/stalls for a specific site key (`nodeId|site`).
  final Map<String, int> siteFailureStreak = {};

  /// Cooldown expiration per site key (`nodeId|site`).
  final Map<String, DateTime> siteCooldownUntil = {};
}

/// Ranked candidate entry produced by [LiveNodeScorer].
@immutable
final class ScoredProxyNode {
  /// Creates a scored node entry.
  const new({
    required this.node,
    required this.score,
    required this.ttfbMs,
    required this.unlocked,
    this.throughputMbps,
    this.inCooldown = false,
  });

  /// Candidate proxy node.
  final ProxyNode node;

  /// Composite live-streaming score (higher is better; typically `0.0..1.0`).
  final double score;

  /// Latest measured TTFB in milliseconds.
  final int ttfbMs;

  /// Whether platform unlock verification passed.
  final bool unlocked;

  /// Observed or measured throughput in Mbps, if available.
  final double? throughputMbps;

  /// Whether this node is currently penalized under failure cooldown.
  final bool inCooldown;
}

/// Computes live-stream-aware composite node scores with geo-affinity, bandwidth
/// weighting, and exponential failure cooldown penalties.
final class LiveNodeScorer {
  /// Creates a scorer with injectable [clock] for deterministic tests.
  new({DateTime Function()? clock}) : _clock = clock ?? _defaultClock;

  static DateTime _defaultClock() => DateTime.now().toUtc();
  final DateTime Function() _clock;
  final Map<String, NodeHealthStats> _stats = {};

  /// Records a successful probe or smooth playback sample for [nodeId].
  void recordSuccess(String nodeId, {String? site, double? observedMbps}) {
    final s = _stats.putIfAbsent(nodeId, NodeHealthStats.new);
    s.stabilityEma = (s.stabilityEma * 0.7) + 0.3;
    if (observedMbps != null && observedMbps > 0) {
      s.observedMbps = s.observedMbps == null ? observedMbps : (s.observedMbps! * 0.6) + (observedMbps * 0.4);
    }
    if (site != null) {
      final key = _siteKey(nodeId, site);
      s.siteFailureStreak.remove(key);
      s.siteCooldownUntil.remove(key);
    }
  }

  /// Records a connection error, HTTP 403/451 block, or playback stall for [nodeId] on [site].
  void recordFailure(String nodeId, {required String site}) {
    final s = _stats.putIfAbsent(nodeId, NodeHealthStats.new);
    s.stabilityEma = (s.stabilityEma * 0.7).clamp(0.05, 1.0);
    final key = _siteKey(nodeId, site);
    final streak = (s.siteFailureStreak[key] ?? 0) + 1;
    s.siteFailureStreak[key] = streak;
    final cooldownSeconds = switch (streak) {
      1 => 60,
      2 => 180,
      _ => 600,
    };
    s.siteCooldownUntil[key] = _clock().add(Duration(seconds: cooldownSeconds));
  }

  /// Clears all penalty and stability memory.
  void reset() => _stats.clear();

  /// Computes a composite score for [node] on [site] given [probe].
  ScoredProxyNode score({
    required ProxyNode node,
    required String site,
    required NodeProbeResult probe,
    NodeSelectionStrategy strategy = NodeSelectionStrategy.balanced,
  }) {
    final now = _clock();
    final profile = SiteRoutingDefaults.profileFor(site);
    final s = _stats[node.id];
    final ttfb = probe.ttfbMs ?? 2500;

    final latencyScore = (1.0 - (ttfb - 40) / 960.0).clamp(0.0, 1.0);
    final mbps = probe.throughputMbps ?? s?.observedMbps;
    final bandwidthScore = mbps == null ? 0.65 : (mbps / 25.0).clamp(0.0, 1.0);
    final geoScore = _geoAffinityScore(profile, node.regionCode);
    final stability = s?.stabilityEma ?? 0.85;

    final key = _siteKey(node.id, site);
    final cooldownUntil = s?.siteCooldownUntil[key];
    final inCooldown = cooldownUntil != null && now.isBefore(cooldownUntil);
    final streak = s?.siteFailureStreak[key] ?? 0;

    var penalty = 0.0;
    if (!probe.isHealthy) penalty += 1.0;
    if (inCooldown) penalty += 0.35 * streak.clamp(1, 3);
    if (profile.penalizedRegions.contains(node.regionCode)) penalty += 0.18;

    if (strategy == NodeSelectionStrategy.highestSpeed && mbps != null && mbps < 2.0) penalty += 0.20;
    final composite = switch (strategy) {
      NodeSelectionStrategy.lowestLatency =>
        0.72 * latencyScore + 0.12 * bandwidthScore + 0.10 * geoScore + 0.06 * stability,
      NodeSelectionStrategy.highestSpeed =>
        0.68 * bandwidthScore + 0.16 * latencyScore + 0.10 * stability + 0.06 * geoScore,
      NodeSelectionStrategy.balanced =>
        0.40 * latencyScore + 0.40 * bandwidthScore + 0.10 * geoScore + 0.10 * stability,
    };

    return ScoredProxyNode(
      node: node,
      score: composite - penalty,
      ttfbMs: ttfb,
      unlocked: probe.unlocked,
      throughputMbps: mbps,
      inCooldown: inCooldown,
    );
  }

  /// Ranks [candidates] for [site] from highest composite score to lowest.
  List<ScoredProxyNode> rank({
    required String site,
    required Iterable<(ProxyNode, NodeProbeResult)> candidates,
    NodeSelectionStrategy strategy = NodeSelectionStrategy.balanced,
  }) {
    final scored =
        [
          for (final (node, probe) in candidates)
            if (probe.isHealthy) score(node: node, site: site, probe: probe, strategy: strategy),
        ]..sort((a, b) {
          final cmp = b.score.compareTo(a.score);
          if (cmp != 0) return cmp;
          return a.ttfbMs.compareTo(b.ttfbMs);
        });
    return scored;
  }

  static double _geoAffinityScore(SiteRoutingProfile profile, String regionCode) {
    if (profile.preferredRegions.isEmpty) return 0.7;
    final idx = profile.preferredRegions.indexOf(regionCode.toUpperCase());
    if (idx == 0) return 1;
    if (idx == 1) return 0.85;
    if (idx >= 2) return 0.70;
    return 0.40;
  }

  static String _siteKey(String nodeId, String site) => '$nodeId|${site.trim().toLowerCase()}';
}
