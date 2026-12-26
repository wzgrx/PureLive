import 'dart:async';
import 'dart:math' as math;

import 'package:live_net/live_net.dart';
import 'package:live_proxy/src/drivers/proxy_core_driver.dart';
import 'package:live_proxy/src/engine/node_scorer.dart';
import 'package:live_proxy/src/engine/site_routing_defaults.dart';
import 'package:live_proxy/src/models/proxy_node.dart';
import 'package:meta/meta.dart';

/// Notification emitted whenever [LiveNodeSelector] auto-switches a site to a standby node.
@immutable
final class ProxyFailoverEvent {
  /// Creates a failover event.
  const new({
    required this.site,
    required this.previousNode,
    required this.nextNode,
    required this.ttfbMs,
    required this.reason,
  });

  /// Affected live platform id.
  final String site;

  /// Node that stalled or failed, if any.
  final ProxyNode? previousNode;

  /// Newly activated standby node.
  final ProxyNode nextNode;

  /// Latest measured latency of [nextNode].
  final int ttfbMs;

  /// Human-readable reason (`connect_failure`, `playback_stall`, `manual_reselect`).
  final String reason;
}

/// Manages 3-stage node probing, per-platform optimal selection, sticky playback
/// hysteresis, and rate-limited automatic failover.
final class LiveNodeSelector {
  /// Creates a selector backed by [scorer] and optional [clock].
  new({
    LiveNodeScorer? scorer,
    DateTime Function()? clock,
    this.cacheTtl = const Duration(minutes: 10),
    this.onFailover,
  }) : _clock = clock ?? _defaultClock,
       scorer = scorer ?? LiveNodeScorer(clock: clock);

  /// Composite scorer shared with telemetry feedback.
  final LiveNodeScorer scorer;

  /// Probe result cache TTL (invalidated immediately on connectivity change).
  final Duration cacheTtl;

  /// Optional callback invoked when automatic failover activates a standby node.
  final void Function(ProxyFailoverEvent event)? onFailover;

  static DateTime _defaultClock() => DateTime.now().toUtc();
  final DateTime Function() _clock;
  ProxyCoreDriver? _driver;
  List<ProxyNode> _nodes = const [];
  final Map<String, SiteProxyRule> _siteRules = {};
  final Map<String, NodeProbeResult> _genericProbes = {};
  final Map<String, NodeProbeResult> _siteProbes = {};
  final Map<String, ProxyNode> _activeBySite = {};
  final Map<String, List<DateTime>> _failoverHistory = {};

  /// Currently attached execution driver.
  ProxyCoreDriver? get driver => _driver;

  /// All loaded candidate nodes.
  List<ProxyNode> get nodes => List.unmodifiable(_nodes);

  /// Current active node selected for [site], if any.
  ProxyNode? activeNodeFor(String site) => _activeBySite[site.trim().toLowerCase()];

  /// Latest cached Stage 1 or Stage 2 probe measurement for [nodeId] (and optional [site]).
  NodeProbeResult? probeResultFor(String nodeId, {String? site}) {
    if (site != null) {
      final specific = _siteProbes[_probeKey(nodeId, site)];
      if (specific != null && _isFresh(specific)) return specific;
    }
    final generic = _genericProbes[nodeId];
    return generic != null && _isFresh(generic) ? generic : null;
  }

  /// Attaches or replaces the active [ProxyCoreDriver].
  void attachDriver(ProxyCoreDriver? driver, {bool clearCache = false}) {
    _driver = driver;
    if (clearCache) invalidateCache();
  }

  /// Replaces the candidate node pool while preserving valid active selections.
  void setNodes(List<ProxyNode> nodes) {
    _nodes = List.unmodifiable(nodes);
    final validIds = {for (final n in nodes) n.id};
    _activeBySite.removeWhere((_, node) => !validIds.contains(node.id));
  }

  /// Replaces per-site routing overrides.
  void setSiteRules(Iterable<SiteProxyRule> rules) {
    _siteRules
      ..clear()
      ..addEntries(rules.map((r) => MapEntry(r.site.trim().toLowerCase(), r)));
  }

  /// Returns the effective routing rule for [site].
  SiteProxyRule ruleFor(String site) {
    final key = site.trim().toLowerCase();
    return _siteRules[key] ?? SiteProxyRule(site: key);
  }

  /// Invalidates all cached probe measurements (call on Wi-Fi <-> Cellular switch).
  void invalidateCache() {
    _genericProbes.clear();
    _siteProbes.clear();
  }

  /// Stage 1: Bounded-concurrency parallel reachability sweep across all nodes.
  Future<Map<String, NodeProbeResult>> sweepAllNodes({
    int concurrency = 8,
    Duration timeout = const Duration(milliseconds: 2500),
    Uri? probeUrl,
  }) async {
    final driver = _driver;
    if (driver == null || !driver.isRunning || _nodes.isEmpty) return const {};
    final url = probeUrl ?? SiteRoutingDefaults.defaultSweepProbeUrl;
    final queue = List<ProxyNode>.of(_nodes);
    final results = <String, NodeProbeResult>{};
    final workerCount = math.min(math.max(1, concurrency), queue.length);

    Future<void> worker() async {
      while (queue.isNotEmpty) {
        final node = queue.removeAt(0);
        final res = await driver.probeNode(node, probeUrl: url, timeout: timeout);
        _genericProbes[node.id] = res;
        results[node.id] = res;
        if (res.isHealthy) scorer.recordSuccess(node.id);
      }
    }

    await Future.wait([for (var i = 0; i < workerCount; i++) worker()]);
    return results;
  }

  /// Stage 2 + Stage 3: Races top region-matched candidates against [site]'s unlock
  /// endpoint, scores them, activates the winner in [driver], and returns ranked nodes.
  Future<List<ScoredProxyNode>> selectBestNodeForSite(
    String site, {
    bool forceReprobe = false,
    int maxCandidates = 5,
    Duration timeout = const Duration(milliseconds: 3000),
  }) async {
    final key = site.trim().toLowerCase();
    final driver = _driver;
    if (driver == null || !driver.isRunning || _nodes.isEmpty) return const [];

    final rule = ruleFor(key);
    final profile = SiteRoutingDefaults.profileFor(key);

    // Pinned single node shortcut.
    if (rule.mode == SiteRouteMode.pinnedNode && rule.pinnedNodeId != null) {
      final pinned = _nodes.where((n) => n.id == rule.pinnedNodeId).firstOrNull;
      if (pinned != null) {
        if (await driver.selectNodeForBucket(profile.bucket, pinned)) {
          _activeBySite[key] = pinned;
        }
        final cached = probeResultFor(pinned.id, site: key);
        final probe =
            cached ??
            await driver.probeNode(
              pinned,
              probeUrl: profile.probeUrl ?? SiteRoutingDefaults.defaultSweepProbeUrl,
              site: key,
              timeout: timeout,
            );
        _siteProbes[_probeKey(pinned.id, key)] = probe;
        return [scorer.score(node: pinned, site: key, probe: probe)];
      }
    }

    // Filter candidate pool by pinned region when requested.
    var pool = _nodes;
    if (rule.mode == SiteRouteMode.pinnedRegion && rule.preferredRegion != null && rule.preferredRegion!.isNotEmpty) {
      final region = rule.preferredRegion!.toUpperCase();
      final filtered = _nodes.where((n) => n.regionCode.toUpperCase() == region).toList();
      if (filtered.isNotEmpty) pool = filtered;
    }

    // Order pool by region affinity + Stage 1 latency so Stage 2 races the best candidates first.
    final shortlist = List<ProxyNode>.of(pool)
      ..sort((a, b) {
        final aIdx = profile.preferredRegions.indexOf(a.regionCode);
        final bIdx = profile.preferredRegions.indexOf(b.regionCode);
        final aRank = aIdx < 0 ? 99 : aIdx;
        final bRank = bIdx < 0 ? 99 : bIdx;
        if (aRank != bRank) return aRank.compareTo(bRank);
        final aMs = _genericProbes[a.id]?.ttfbMs ?? 99999;
        final bMs = _genericProbes[b.id]?.ttfbMs ?? 99999;
        return aMs.compareTo(bMs);
      });

    final probePool = shortlist.take(math.max(1, maxCandidates)).toList();
    final targetProbeUrl = profile.probeUrl ?? SiteRoutingDefaults.defaultSweepProbeUrl;

    final measured = await Future.wait([
      for (final node in probePool)
        () async {
          final cacheKey = _probeKey(node.id, key);
          final existing = _siteProbes[cacheKey];
          if (!forceReprobe && existing != null && _isFresh(existing)) {
            return (node, existing);
          }
          final res = await driver.probeNode(node, probeUrl: targetProbeUrl, site: key, timeout: timeout);
          _siteProbes[cacheKey] = res;
          if (res.isHealthy) {
            scorer.recordSuccess(node.id, site: key, observedMbps: res.throughputMbps);
          } else {
            scorer.recordFailure(node.id, site: key);
          }
          return (node, res);
        }(),
    ]);

    final ranked = scorer.rank(site: key, candidates: measured);
    if (ranked.isEmpty) return const [];

    // Sticky hysteresis: keep currently active healthy node unless forceReprobe or unhealthy.
    final current = _activeBySite[key];
    if (!forceReprobe && current != null) {
      final currentRanked = ranked.where((r) => r.node.id == current.id && !r.inCooldown).firstOrNull;
      if (currentRanked != null && (ranked.first.score - currentRanked.score) < 0.25) {
        return ranked;
      }
    }

    final winner = ranked.first.node;
    if (await driver.selectNodeForBucket(profile.bucket, winner)) {
      _activeBySite[key] = winner;
    }
    return ranked;
  }

  /// Feeds real playback health telemetry and performs loop-guarded automatic failover
  /// on connect failures or repeated stalls (single driver commit; only updates active
  /// selection and emits [ProxyFailoverEvent] when the driver confirms the switch).
  Future<ProxyFailoverEvent?> reportPlaybackEvent(
    String site, {
    required bool failedOrStalled,
    double? observedMbps,
    String reason = 'playback_stall',
  }) async {
    final key = site.trim().toLowerCase();
    final current = _activeBySite[key];
    if (!failedOrStalled) {
      if (current != null) scorer.recordSuccess(current.id, site: key, observedMbps: observedMbps);
      return null;
    }

    final driver = _driver;
    if (driver == null || !driver.isRunning || _nodes.isEmpty) return null;
    if (current != null) scorer.recordFailure(current.id, site: key);
    if (!_canFailover(key)) return null;

    final ranked = await _rankForSite(key, forceReprobe: true);
    final next = ranked.where((r) => r.node.id != current?.id).firstOrNull ?? ranked.firstOrNull;
    if (next == null) return null;

    final profile = SiteRoutingDefaults.profileFor(key);
    final switched = await driver.selectNodeForBucket(profile.bucket, next.node);
    if (!switched) return null;
    _activeBySite[key] = next.node;
    _recordFailoverTimestamp(key);

    final event = ProxyFailoverEvent(
      site: key,
      previousNode: current,
      nextNode: next.node,
      ttfbMs: next.ttfbMs,
      reason: reason,
    );
    onFailover?.call(event);
    return event;
  }

  /// Resolves the live loopback [HttpProxyRoute] for [site] according to active rules & driver.
  HttpProxyRoute? activeRouteForSite(String site) {
    final driver = _driver;
    if (driver == null || !driver.isRunning) return null;
    final key = site.trim().toLowerCase();
    final rule = ruleFor(key);
    final profile = SiteRoutingDefaults.profileFor(key);
    final needsProxy = switch (rule.mode) {
      SiteRouteMode.direct => false,
      SiteRouteMode.auto => profile.proxyByDefault,
      SiteRouteMode.proxyAuto || SiteRouteMode.pinnedRegion || SiteRouteMode.pinnedNode => true,
    };
    if (!needsProxy) return null;
    final bucket = profile.bucket == SiteRoutingBucket.domesticDirect
        ? SiteRoutingBucket.overseasGlobal
        : profile.bucket;
    return driver.routeForBucket(bucket);
  }

  Future<List<ScoredProxyNode>> _rankForSite(
    String key, {
    required bool forceReprobe,
    int maxCandidates = 5,
    Duration timeout = const Duration(milliseconds: 3000),
  }) async {
    final driver = _driver;
    if (driver == null || !driver.isRunning || _nodes.isEmpty) return const [];
    final rule = ruleFor(key);
    final profile = SiteRoutingDefaults.profileFor(key);
    var pool = _nodes;
    if (rule.mode == SiteRouteMode.pinnedRegion && rule.preferredRegion != null && rule.preferredRegion!.isNotEmpty) {
      final region = rule.preferredRegion!.toUpperCase();
      final filtered = _nodes.where((n) => n.regionCode.toUpperCase() == region).toList();
      if (filtered.isNotEmpty) pool = filtered;
    }
    final shortlist = List<ProxyNode>.of(pool)
      ..sort((a, b) {
        final aIdx = profile.preferredRegions.indexOf(a.regionCode);
        final bIdx = profile.preferredRegions.indexOf(b.regionCode);
        final aRank = aIdx < 0 ? 99 : aIdx;
        final bRank = bIdx < 0 ? 99 : bIdx;
        if (aRank != bRank) return aRank.compareTo(bRank);
        final aMs = _genericProbes[a.id]?.ttfbMs ?? 99999;
        final bMs = _genericProbes[b.id]?.ttfbMs ?? 99999;
        return aMs.compareTo(bMs);
      });
    final probePool = shortlist.take(math.max(1, maxCandidates)).toList();
    final targetProbeUrl = profile.probeUrl ?? SiteRoutingDefaults.defaultSweepProbeUrl;
    final measured = await Future.wait([
      for (final node in probePool)
        () async {
          final cacheKey = _probeKey(node.id, key);
          final existing = _siteProbes[cacheKey];
          if (!forceReprobe && existing != null && _isFresh(existing)) return (node, existing);
          final res = await driver.probeNode(node, probeUrl: targetProbeUrl, site: key, timeout: timeout);
          _siteProbes[cacheKey] = res;
          if (res.isHealthy) {
            scorer.recordSuccess(node.id, site: key, observedMbps: res.throughputMbps);
          } else {
            scorer.recordFailure(node.id, site: key);
          }
          return (node, res);
        }(),
    ]);
    return scorer.rank(site: key, candidates: measured);
  }

  bool _isFresh(NodeProbeResult result) => _clock().difference(result.probedAt) <= cacheTtl;

  bool _canFailover(String siteKey) {
    final cutoff = _clock().subtract(const Duration(minutes: 2));
    final list = _failoverHistory[siteKey];
    if (list == null) return true;
    list.removeWhere((t) => t.isBefore(cutoff));
    return list.length < 3;
  }

  void _recordFailoverTimestamp(String siteKey) {
    _failoverHistory.putIfAbsent(siteKey, () => []).add(_clock());
  }

  static String _probeKey(String nodeId, String site) => '$nodeId|${site.trim().toLowerCase()}';
}

/// Site-aware `live_net` [ProxyPolicy] powered by [LiveNodeSelector].
final class SmartProxyPolicy implements ProxyPolicy {
  /// Creates a smart policy delegating fallback traffic to [fallback].
  new({required this.selector, required this.isEnabled, this.fallback = const FixedProxyPolicy()});

  /// Selector resolving active per-site loopback proxy endpoints.
  final LiveNodeSelector selector;

  /// Dynamic enablement predicate (false when user chooses manual mode).
  final bool Function() isEnabled;

  /// Legacy manual fallback policy.
  final ProxyPolicy fallback;

  @override
  ProxyRoute routeFor(String site, Uri url) {
    if (_isLoopbackHost(url.host)) return const DirectRoute();
    if (!isEnabled()) return fallback.routeFor(site, url);
    final smartRoute = selector.activeRouteForSite(site);
    return smartRoute ?? const DirectRoute();
  }

  static bool _isLoopbackHost(String host) {
    final h = host.trim().toLowerCase();
    return h == 'localhost' || h == '127.0.0.1' || h == '::1' || h.startsWith('127.');
  }
}
