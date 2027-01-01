import 'dart:async';
import 'dart:math' as math;

import 'package:live_net/live_net.dart';
import 'package:live_proxy/src/drivers/proxy_core_driver.dart';
import 'package:live_proxy/src/drivers/system_proxy_resolver.dart';
import 'package:live_proxy/src/engine/node_scorer.dart';
import 'package:live_proxy/src/engine/site_routing_defaults.dart';
import 'package:live_proxy/src/models/proxy_node.dart';
import 'package:meta/meta.dart';

/// Domestic sites explicitly routed through a proxy use the global listener.
SiteRoutingBucket effectiveBucketFor(SiteRoutingBucket bucket) =>
    bucket == SiteRoutingBucket.domesticDirect ? SiteRoutingBucket.overseasGlobal : bucket;

SiteRoutingBucket _bucketFor(String site) => effectiveBucketFor(SiteRoutingDefaults.profileFor(site).bucket);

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
    this._strategy = NodeSelectionStrategy.balanced,
  }) : _clock = clock ?? _defaultClock,
       scorer = scorer ?? LiveNodeScorer(clock: clock);

  /// Default ranking preference for automatic and explicit selection.
  NodeSelectionStrategy get strategy => _strategy;
  NodeSelectionStrategy _strategy;
  set strategy(NodeSelectionStrategy value) {
    invalidateSelection();
    _strategy = value;
  }

  int _selectionEpoch = 0;

  /// Version checked by room-entry work waiting for a controller.
  int get selectionEpoch => _selectionEpoch;

  /// Invalidate earlier races synchronously when a manual operation begins.
  void invalidateSelection() => _selectionEpoch++;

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
  final Map<SiteRoutingBucket, ProxyNode> _activeByBucket = {};
  final Map<SiteRoutingBucket, String> _selectedByBucket = {};
  final Map<String, List<DateTime>> _failoverHistory = {};

  /// Currently attached execution driver.
  ProxyCoreDriver? get driver => _driver;

  /// All loaded candidate nodes.
  List<ProxyNode> get nodes => List.unmodifiable(_nodes);

  /// Current active node selected for [site], if any.
  ProxyNode? activeNodeFor(String site) => _usesProxy(site) ? _activeByBucket[_bucketFor(site)] : null;

  bool _usesProxy(String site) => switch (ruleFor(site).mode) {
    SiteRouteMode.direct => false,
    SiteRouteMode.auto => SiteRoutingDefaults.requiresProxyByDefault(site),
    _ => true,
  };

  /// Last valid pin wins when several sites share the same physical selector,
  /// ordered chronologically so the most recently pinned bucket is last.
  Map<SiteRoutingBucket, String> get initialSelections {
    final ids = _nodes.map((node) => node.id).toSet();
    final ordered = <SiteRoutingBucket, String>{};
    for (final rule in _siteRules.values) {
      if (rule.mode == SiteRouteMode.pinnedNode && ids.contains(rule.pinnedNodeId)) {
        final bucket = _bucketFor(rule.site);
        ordered
          ..remove(bucket)
          ..[bucket] = rule.pinnedNodeId!;
      }
    }
    return ordered;
  }

  /// Restore persisted pins on a connected bridge without running auto-selection.
  Future<void> applyPinnedSelections() async {
    final epoch = _selectionEpoch;
    final driver = _driver;
    final entries = initialSelections.entries;
    if (entries.isEmpty) return;
    final toApply = (driver != null && _sharesSingleSelector(driver)) ? [entries.last] : entries;
    for (final entry in toApply) {
      if (epoch != _selectionEpoch) return;
      final node = _nodes.firstWhere((node) => node.id == entry.value);
      await _commit(entry.key, node, epoch, skipIfActive: true);
    }
  }

  /// Explicitly activate a node and cancel any earlier background race.
  Future<bool> selectNode(String site, ProxyNode node) {
    invalidateSelection();
    return _commit(_bucketFor(site), node, _selectionEpoch);
  }

  bool _sharesSingleSelector(ProxyCoreDriver driver) =>
      (driver is ClashApiBridgeDriver && driver.bucketSelectors == null) || driver is LocalRelayDriver;

  void _recordActive(ProxyCoreDriver driver, SiteRoutingBucket bucket, ProxyNode node, {bool markAllSticky = false}) {
    if (_sharesSingleSelector(driver)) {
      _selectedByBucket.clear();
      for (final b in SiteRoutingBucket.values) {
        if (b != SiteRoutingBucket.domesticDirect) {
          _activeByBucket[b] = node;
          if (markAllSticky) _selectedByBucket[b] = node.id;
        }
      }
      if (!markAllSticky) _selectedByBucket[bucket] = node.id;
    } else {
      _activeByBucket[bucket] = node;
      _selectedByBucket[bucket] = node.id;
    }
  }

  /// Syncs the physical active node reported by a single-selector external controller.
  void syncSharedActiveNode(String? activeName) {
    final trimmed = activeName?.trim();
    final driver = _driver;
    if (trimmed == null || trimmed.isEmpty || driver == null || !_sharesSingleSelector(driver)) return;
    final matched = _nodes
        .where((n) => n.clashProxyName == trimmed || n.name == trimmed || n.id == trimmed)
        .firstOrNull;
    if (matched != null) {
      _selectedByBucket.clear();
      for (final b in SiteRoutingBucket.values) {
        if (b != SiteRoutingBucket.domesticDirect) _activeByBucket[b] = matched;
      }
    }
  }

  Future<void> _switchChain = Future.value();

  Future<bool> _commit(SiteRoutingBucket bucket, ProxyNode node, int epoch, {bool skipIfActive = false}) {
    final driver = _driver;
    final next = _switchChain.then((_) async {
      if (epoch != _selectionEpoch ||
          driver == null ||
          !driver.isRunning ||
          !identical(driver, _driver) ||
          !_nodes.any((n) => n.id == node.id)) {
        return false;
      }
      // Check inside the queue, after any earlier PUT has updated the physical selection.
      if (skipIfActive && _activeByBucket[bucket]?.id == node.id) return true;
      if (!await driver.selectNodeForBucket(bucket, node) || !identical(driver, _driver) || !driver.isRunning) {
        return false;
      }
      _recordActive(driver, bucket, node);
      return epoch == _selectionEpoch;
    });
    _switchChain = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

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
  void attachDriver(
    ProxyCoreDriver? driver, {
    bool clearCache = false,
    Map<SiteRoutingBucket, String> initialSelections = const {},
  }) {
    if (!identical(driver, _driver)) {
      _activeByBucket.clear();
      _selectedByBucket.clear();
      if (driver is ClashApiBridgeDriver && driver.hasIsolatedProbe) invalidateCache();
    }
    for (final entry in initialSelections.entries) {
      final node = _nodes.where((node) => node.id == entry.value).firstOrNull;
      if (node != null) _activeByBucket[effectiveBucketFor(entry.key)] = node;
    }
    _driver = driver;
    if (clearCache) invalidateCache();
  }

  /// Replaces the candidate node pool while preserving valid active selections.
  void setNodes(List<ProxyNode> nodes) {
    _nodes = List.unmodifiable(nodes);
    final validIds = {for (final n in nodes) n.id};
    _activeByBucket.removeWhere((_, node) => !validIds.contains(node.id));
    _selectedByBucket.removeWhere((_, id) => !validIds.contains(id));
    _genericProbes.removeWhere((id, _) => !validIds.contains(id));
    _siteProbes.removeWhere((_, probe) => !validIds.contains(probe.nodeId));
  }

  /// Replaces per-site routing overrides.
  void setSiteRules(Iterable<SiteProxyRule> rules) {
    invalidateSelection();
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

  /// Rechecks one node and updates the same cache used by sweeps and selection.
  Future<NodeProbeResult> probeSingleNode(
    ProxyNode node, {
    ProxyCoreDriver? probeDriver,
    Duration timeout = const Duration(milliseconds: 2500),
    Uri? probeUrl,
  }) async {
    final attached = _driver;
    final driver = probeDriver ?? attached;
    if (driver == null || !driver.isRunning) {
      return NodeProbeResult(nodeId: node.id, reachable: false, unlocked: false, probedAt: _clock(), error: '连接失败');
    }
    final url = probeUrl ?? SiteRoutingDefaults.defaultSweepProbeUrl;
    final result = await driver.probeNode(node, probeUrl: url, timeout: timeout);
    if (identical(attached, _driver) && driver.isRunning) {
      _genericProbes[node.id] = result;
      if (result.isHealthy) scorer.recordSuccess(node.id);
    }
    return result;
  }

  /// Commits one shared selector switch before exposing the winner across overseas sites.
  Future<bool> activateOverseasNode(ProxyNode node) async {
    final epoch = ++_selectionEpoch;
    final buckets = SiteRoutingDefaults.overseasSites.map(_bucketFor).toSet();
    final driver = _driver;
    final shared = driver is ClashApiBridgeDriver && driver.bucketSelectors == null;
    for (final bucket in buckets) {
      if (!await _commit(bucket, node, epoch)) return false;
      if (shared) {
        for (final key in buckets) {
          _activeByBucket[key] = node;
        }
        break;
      }
    }
    return true;
  }

  /// Stage 1: Bounded-concurrency parallel reachability sweep across all nodes.
  Future<Map<String, NodeProbeResult>> sweepAllNodes({
    int concurrency = 8,
    ProxyCoreDriver? probeDriver,
    Duration timeout = const Duration(milliseconds: 2500),
    Uri? probeUrl,
  }) async {
    final attached = _driver;
    final driver = probeDriver ?? attached;
    if (driver == null || !driver.isRunning || _nodes.isEmpty) return const {};
    final queue = _nodes;
    var cursor = 0;
    final results = <String, NodeProbeResult>{};
    final workerCount = math.min(math.max(1, concurrency), queue.length);

    Future<void> worker() async {
      while (cursor < queue.length && identical(attached, _driver) && driver.isRunning) {
        final node = queue[cursor++];
        results[node.id] = await probeSingleNode(node, probeDriver: driver, probeUrl: probeUrl, timeout: timeout);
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
    int maxCandidates = 12,
    NodeSelectionStrategy? strategy,
    bool measureSpeed = false,
    Duration timeout = const Duration(milliseconds: 3000),
  }) async {
    final key = site.trim().toLowerCase();
    final driver = _driver;
    if (driver == null || !driver.isRunning || _nodes.isEmpty) return const [];

    final epoch = _selectionEpoch;
    final rule = ruleFor(key);
    final bucket = _bucketFor(key);
    if (!_usesProxy(key)) return const [];
    final pinned = rule.mode == SiteRouteMode.pinnedNode ? rule.pinnedNodeId : null;
    if (pinned != null) {
      final node = _nodes.where((n) => n.id == pinned).firstOrNull;
      if (node == null || !await _commit(bucket, node, epoch)) return const [];
    }

    final ranked = await _rankForSite(
      key,
      forceReprobe: forceReprobe,
      maxCandidates: maxCandidates,
      timeout: timeout,
      strategy: strategy,
      onlyNode: pinned,
      measureSpeed: measureSpeed,
    );
    if (ranked.isEmpty || epoch != _selectionEpoch || !identical(driver, _driver) || !driver.isRunning) return const [];
    if (pinned != null) return ranked;

    // Sticky hysteresis: keep currently active healthy node only when it was chosen for this bucket.
    final current = activeNodeFor(key);
    if (!forceReprobe && current != null && _selectedByBucket[bucket] == current.id) {
      final currentRanked = ranked.where((r) => r.node.id == current.id && !r.inCooldown).firstOrNull;
      if (currentRanked != null && (ranked.first.score - currentRanked.score) < 0.25) {
        return ranked;
      }
    }

    final winner = ranked.first.node;
    final latest = ruleFor(key);
    if (latest.mode == SiteRouteMode.pinnedNode && latest.pinnedNodeId != winner.id) return const [];
    return await _commit(bucket, winner, epoch) ? ranked : const [];
  }

  /// Feeds real playback health telemetry and performs loop-guarded automatic failover
  /// on connect failures or repeated stalls (single driver commit; only updates active
  /// selection and emits [ProxyFailoverEvent] when the driver confirms the switch).
  Future<ProxyFailoverEvent?> reportPlaybackEvent(
    String site, {
    required bool failedOrStalled,
    double? observedMbps,
    String reason = 'playback_stall',
    NodeSelectionStrategy? strategy,
    bool measureSpeed = false,
  }) async {
    final key = site.trim().toLowerCase();
    var current = activeNodeFor(key);
    if (!failedOrStalled) {
      if (current != null) scorer.recordSuccess(current.id, site: key, observedMbps: observedMbps);
      return null;
    }

    final driver = _driver;
    if (driver == null || !driver.isRunning || _nodes.isEmpty) return null;
    if (!_usesProxy(key)) return null;
    final epoch = _selectionEpoch;
    String? excludeTargetName;
    if (driver is ClashApiBridgeDriver && _sharesSingleSelector(driver)) {
      final remote = await driver.fetchActiveSelection();
      if (!identical(driver, _driver) || !driver.isRunning || epoch != _selectionEpoch) return null;
      if (remote == null || remote.trim().isEmpty) return null;
      excludeTargetName = remote.trim();
      syncSharedActiveNode(excludeTargetName);
      current = activeNodeFor(key);
    } else if (driver is ClashApiBridgeDriver && current != null) {
      excludeTargetName = driver.targetNameFor(current);
    }
    if (current != null) scorer.recordFailure(current.id, site: key);
    if (!_canFailover(key)) return null;

    final ranked = await _rankForSite(
      key,
      forceReprobe: true,
      strategy: strategy,
      measureSpeed: measureSpeed,
      excludeNode: current?.id,
      excludeTargetName: excludeTargetName,
    );
    final next = ranked
        .where(
          (r) =>
              r.node.id != current?.id &&
              (excludeTargetName == null ||
                  driver is! ClashApiBridgeDriver ||
                  driver.targetNameFor(r.node) != excludeTargetName),
        )
        .firstOrNull;
    if (next == null || !identical(driver, _driver) || activeNodeFor(key) != current) return null;
    if (!await _commit(_bucketFor(key), next.node, epoch)) return null;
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
  HttpProxyRoute? activeRouteForSite(String site, [Uri? url]) {
    final driver = _driver;
    if (driver == null || !driver.isRunning || !_usesProxy(site)) return null;
    final bucket = _bucketFor(site);
    if (driver is SystemProxyDriver && url != null) return driver.routeForUri(bucket, url);
    return driver.routeForBucket(bucket);
  }

  Future<List<ScoredProxyNode>> _rankForSite(
    String key, {
    required bool forceReprobe,
    String? onlyNode,
    String? excludeNode,
    String? excludeTargetName,
    int maxCandidates = 12,
    NodeSelectionStrategy? strategy,
    bool measureSpeed = false,
    Duration timeout = const Duration(milliseconds: 3000),
  }) async {
    final driver = _driver;
    if (driver == null || !driver.isRunning || _nodes.isEmpty) return const [];
    final rule = ruleFor(key);
    final profile = SiteRoutingDefaults.profileFor(key);
    final epoch = _selectionEpoch;
    var pool = _nodes
        .where(
          (n) =>
              n.id != excludeNode &&
              (excludeTargetName == null ||
                  driver is! ClashApiBridgeDriver ||
                  driver.targetNameFor(n) != excludeTargetName) &&
              (onlyNode == null || onlyNode == n.id),
        )
        .toList();
    if (rule.mode == SiteRouteMode.pinnedRegion && rule.preferredRegion != null && rule.preferredRegion!.isNotEmpty) {
      final region = rule.preferredRegion!.toUpperCase();
      final filtered = pool.where((n) => n.regionCode.toUpperCase() == region).toList();
      if (filtered.isNotEmpty) pool = filtered;
    }
    final shortlist = List<ProxyNode>.of(pool)
      ..sort((a, b) {
        final aIdx = profile.preferredRegions.indexOf(a.regionCode);
        final bIdx = profile.preferredRegions.indexOf(b.regionCode);
        final aRank = aIdx < 0 ? 99 : aIdx;
        final bRank = bIdx < 0 ? 99 : bIdx;
        if (aRank != bRank) return aRank.compareTo(bRank);
        final aMs = probeResultFor(a.id)?.ttfbMs ?? 99999;
        final bMs = probeResultFor(b.id)?.ttfbMs ?? 99999;
        return aMs.compareTo(bMs);
      });
    final probePool = shortlist.take(math.max(1, maxCandidates)).toList();
    final targetProbeUrl = profile.probeUrl ?? SiteRoutingDefaults.defaultSweepProbeUrl;
    final isolated = driver is ClashApiBridgeDriver && driver.hasIsolatedProbe;
    bool current() => epoch == _selectionEpoch && identical(driver, _driver) && driver.isRunning;
    final measured = await Future.wait([
      for (final node in probePool)
        () async {
          final cached = _siteProbes[_probeKey(node.id, key)];
          if (!forceReprobe && cached != null && _isFresh(cached)) return (node, cached);
          final probe = await driver.probeNode(node, probeUrl: targetProbeUrl, site: key, timeout: timeout);
          // A positive sing-box delay says nothing about the target HTTP status.
          if (current() && (!isolated || !probe.isHealthy)) _recordProbe(key, probe);
          return (node, probe);
        }(),
    ]);
    if (!current()) return const [];
    final effectiveStrategy = strategy ?? this.strategy;
    final speed =
        measureSpeed ||
        (effectiveStrategy != NodeSelectionStrategy.lowestLatency && (driver is! ClashApiBridgeDriver || isolated));
    final healthy = measured.where((pair) => pair.$2.isHealthy).toList()
      ..sort((a, b) => a.$2.ttfbMs!.compareTo(b.$2.ttfbMs!));
    final candidates = <(ProxyNode, NodeProbeResult)>[];
    for (final (node, latency) in healthy) {
      if (isolated && candidates.length == 4) break;
      var probe = latency;
      if (isolated && !identical(_siteProbes[_probeKey(node.id, key)], latency)) {
        final status = await driver.verifyNodeUnlock(driver.targetNameFor(node), targetProbeUrl, timeout: timeout);
        if (!current()) return const [];
        final unlocked = status != null && status >= 200 && status < 400;
        probe = NodeProbeResult(
          nodeId: node.id,
          site: key,
          reachable: status != null,
          unlocked: unlocked,
          ttfbMs: latency.ttfbMs,
          probedAt: latency.probedAt,
          httpStatus: status,
          error: unlocked ? null : (status == null ? 'HTTP probe failed' : 'HTTP $status'),
        );
        _recordProbe(key, probe);
        if (!unlocked) continue;
      }
      if (speed && candidates.length < 4 && onlyNode == null) {
        final mbps = await driver.measureNodeThroughputMbps(node);
        if (!current()) return const [];
        if (mbps != null && mbps.isFinite && mbps > 0) {
          probe = probe.copyWith(throughputMbps: mbps);
          _recordProbe(key, probe);
        }
      }
      candidates.add((node, probe));
    }
    return scorer.rank(site: key, candidates: candidates, strategy: effectiveStrategy);
  }

  void _recordProbe(String key, NodeProbeResult probe) {
    _siteProbes[_probeKey(probe.nodeId, key)] = probe;
    _genericProbes[probe.nodeId] = probe;
    if (probe.isHealthy) {
      scorer.recordSuccess(probe.nodeId, site: key, observedMbps: probe.throughputMbps);
    } else {
      scorer.recordFailure(probe.nodeId, site: key);
    }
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
    final smartRoute = selector.activeRouteForSite(site, url);
    return smartRoute ?? const DirectRoute();
  }

  static bool _isLoopbackHost(String host) {
    final h = host.trim().toLowerCase();
    return h == 'localhost' || h == '127.0.0.1' || h == '::1' || h.startsWith('127.');
  }
}
