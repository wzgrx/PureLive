import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../design64/async_action64.dart';
import '../design64/interaction_64.dart';
import '../design64/liquid_glass_surface64.dart';
import '../design64/motion_policy64.dart';
import '../design64/number_flow64.dart';
import '../design64/single_cursor_bar_64.dart';
import '../design64/tokens_64.dart';
import '../room64/panel.dart';
import '../themes/astra_theme.dart';
import '../tokens/surface_scale.dart';
import 'framework.dart' show SurfaceSpec64;

/// Layer-2 Studio 6.4 extension entrypoint for mainline `live_proxy` VPN &
/// subscription management (`proxy.hub`, `proxy.nodes`, `proxy.room_sheet`,
/// `proxy.tv`).
Widget? buildExtProxyVpn64(
  BuildContext context,
  SurfaceSpec64 spec, {
  required VoidCallback onBack,
  required ValueChanged<String> onNavigate,
  required ValueChanged<String> onToast,
}) {
  return switch (spec.id) {
    'proxy.hub' => _ProxyHubView64(
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    'proxy.nodes' => _ProxyNodesView64(
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    'proxy.room_sheet' => _ProxyRoomSheetView64(
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    'proxy.tv' => _ProxyTvView64(
      spec: spec,
      onBack: onBack,
      onNavigate: onNavigate,
      onToast: onToast,
    ),
    _ => null,
  };
}

enum _ProxyMode64 { singboxLoopback, clashBridge, localForward, direct }

final _proxySessions = Expando<_ProxySession64>();

_ProxySession64 _proxySession(BuildContext context) =>
    _proxySessions[Navigator.maybeOf(context) ?? context] ??= _ProxySession64();

class _ProxySession64 {
  final selected = ValueNotifier(_defaultProxyNodes64.first);
  var nodes = _defaultProxyNodes64;
  int strategy = 0;
  _ProxyMode64? mode;
  bool running = true;
  final Set<String> proxiedSites = {..._overseasSites64};

  List<_ProxyNode64> get ranked => nodes.toList()..sort((a, b) {
    final order = switch (strategy) {
      1 => a.latencyMs.compareTo(b.latencyMs),
      2 => b.mbps.compareTo(a.mbps),
      _ => (b.mbps - b.latencyMs).compareTo(a.mbps - a.latencyMs),
    };
    return order != 0 ? order : a.id.compareTo(b.id);
  });
}

Widget _pxBody(List<Widget> children) => Align(
  alignment: Alignment.topCenter,
  child: ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 820),
    child: Column(children: children),
  ),
);

final class _ProxyNode64 {
  const _ProxyNode64({
    required this.id,
    required this.name,
    required this.regionCode,
    required this.regionLabel,
    required this.protocol,
    required this.latencyMs,
    required this.mbps,
    required this.unlocks,
  });

  final String id;
  final String name;
  final String regionCode;
  final String regionLabel;
  final String protocol;
  final int latencyMs;
  final int mbps;
  final List<String> unlocks;

  _ProxyNode64 copyWith({int? latencyMs, int? mbps}) => _ProxyNode64(
    id: id,
    name: name,
    regionCode: regionCode,
    regionLabel: regionLabel,
    protocol: protocol,
    latencyMs: latencyMs ?? this.latencyMs,
    mbps: mbps ?? this.mbps,
    unlocks: unlocks,
  );
}

const List<_ProxyNode64> _defaultProxyNodes64 = [
  _ProxyNode64(
    id: 'jp-tokyo-02',
    name: 'JP-Tokyo-02',
    regionCode: 'JP',
    regionLabel: '日本',
    protocol: 'VLESS-Reality',
    latencyMs: 38,
    mbps: 148,
    unlocks: ['Twitch', 'YouTube', 'SOOP'],
  ),
  _ProxyNode64(
    id: 'jp-osaka-05',
    name: 'JP-Osaka-05',
    regionCode: 'JP',
    regionLabel: '日本',
    protocol: 'Hysteria2',
    latencyMs: 44,
    mbps: 186,
    unlocks: ['Twitch', 'YouTube', 'CHZZK'],
  ),
  _ProxyNode64(
    id: 'sg-edge-01',
    name: 'SG-Edge-01',
    regionCode: 'SG',
    regionLabel: '新加坡',
    protocol: 'TUIC v5',
    latencyMs: 56,
    mbps: 162,
    unlocks: ['Twitch', 'YouTube', 'Kick'],
  ),
  _ProxyNode64(
    id: 'hk-bgp-03',
    name: 'HK-BGP-03',
    regionCode: 'HK',
    regionLabel: '香港',
    protocol: 'VLESS-Reality',
    latencyMs: 29,
    mbps: 124,
    unlocks: ['YouTube', 'SOOP'],
  ),
  _ProxyNode64(
    id: 'tw-taipei-04',
    name: 'TW-Taipei-04',
    regionCode: 'TW',
    regionLabel: '台湾',
    protocol: 'Trojan',
    latencyMs: 49,
    mbps: 112,
    unlocks: ['Twitch', 'YouTube', 'SOOP'],
  ),
  _ProxyNode64(
    id: 'us-la-09',
    name: 'US-LA-09',
    regionCode: 'US',
    regionLabel: '美国',
    protocol: 'Hysteria2',
    latencyMs: 134,
    mbps: 210,
    unlocks: ['Twitch', 'YouTube', 'Kick'],
  ),
];

const _overseasSites64 = ['Twitch', 'YouTube', 'Kick', 'CHZZK', 'SOOP', 'TikTok'];
const _domesticSites64 = ['哔哩哔哩', '斗鱼', '虎牙', '抖音'];

Widget _pxCard(
  BuildContext context, {
  required Widget child,
  EdgeInsetsGeometry padding = const EdgeInsets.all(14),
  Color? color,
  Color? borderColor,
  double radius = SurfaceScale64.card,
  double? borderWidth,
}) {
  final tokens = PureLiveTokens64.of(context);
  final showTopRim =
      tokens.isDark &&
      !tokens.highContrast &&
      tokens.materiality != MaterialityTier64.solidContrast;
  final shape = SurfaceScale64.squircle(
    radius,
    side: BorderSide(
      color: borderColor ?? tokens.cardHairline,
      width: borderWidth ?? tokens.borderWidth,
    ),
  );
  return Material(
    color: color ?? tokens.surface,
    shape: shape,
    clipBehavior: Clip.antiAlias,
    child: showTopRim
        ? Stack(
            children: [
              Padding(padding: padding, child: child),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: 1,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(gradient: tokens.topSpecularRim),
                  ),
                ),
              ),
            ],
          )
        : Padding(padding: padding, child: child),
  );
}

Widget _pxPill(
  BuildContext context,
  String text, {
  required Color foreground,
  required Color background,
  Color? borderColor,
  IconData? icon,
  int maxLines = 1,
  Key? key,
}) {
  return DecoratedBox(
    key: key,
    decoration: ShapeDecoration(
      color: background,
      shape: SurfaceScale64.squircle(
        9,
        side: borderColor == null
            ? BorderSide.none
            : BorderSide(color: borderColor, width: 0.75),
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13.5, color: foreground),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: maxLines,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: foreground,
                height: 1.2,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

Widget _pxHeader(
  BuildContext context, {
  required String title,
  required String subtitle,
  required VoidCallback onBack,
  List<Widget> actions = const [],
}) {
  final tokens = PureLiveTokens64.of(context);
  return DecoratedBox(
    decoration: BoxDecoration(
      color: tokens.surface,
      border: Border(
        bottom: BorderSide(color: tokens.hairline, width: tokens.borderWidth),
      ),
    ),
    child: SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 6, 10, 8),
        child: Row(
          children: [
            IconButton(
              tooltip: '返回',
              onPressed: onBack,
              icon: Icon(Icons.arrow_back_rounded, color: tokens.ink),
            ),
            const SizedBox(width: 2),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: tokens.ink,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: tokens.inkMuted),
                  ),
                ],
              ),
            ),
            ...actions,
          ],
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// 1. proxy.hub — 代理订阅与智能选优总控
// ---------------------------------------------------------------------------

class _ProxyHubView64 extends StatefulWidget {
  const _ProxyHubView64({
    required this.spec,
    required this.onBack,
    required this.onNavigate,
    required this.onToast,
  });

  final SurfaceSpec64 spec;
  final VoidCallback onBack;
  final ValueChanged<String> onNavigate;
  final ValueChanged<String> onToast;

  @override
  State<_ProxyHubView64> createState() => _ProxyHubView64State();
}

class _ProxyHubView64State extends State<_ProxyHubView64> {
  late final _session = _proxySession(context);
  _ProxyMode64 get _mode => _session.mode!;
  bool get _enabled => _mode != _ProxyMode64.direct && _session.running;
  late bool _singboxExpanded;
  bool _autoFailover = true;
  int _tokyoNodes = 18;
  int _sgNodes = 12;
  Set<String> get _proxiedSites => _session.proxiedSites;

  void _syncFromStage(String stage) {
    _session.mode = switch (stage) {
      'direct' => _ProxyMode64.direct,
      'bridge' => _ProxyMode64.clashBridge,
      'forward' => _ProxyMode64.localForward,
      'singbox' => _ProxyMode64.singboxLoopback,
      _ => _session.mode ?? _ProxyMode64.singboxLoopback,
    };
    _singboxExpanded = stage == 'singbox' || !_session.running;
  }

  @override
  void initState() {
    super.initState();
    _syncFromStage(widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant _ProxyHubView64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage) {
      _syncFromStage(widget.spec.stage);
    }
  }

  String get _endpointLabel => switch (_mode) {
    _ProxyMode64.direct => '全局直连 · 代理已关闭',
    _ProxyMode64.singboxLoopback => _enabled
        ? '127.0.0.1:17890 · 内置 sing-box'
        : 'sing-box 已停止',
    _ProxyMode64.clashBridge => '127.0.0.1:9090 · Clash API 桥接',
    _ProxyMode64.localForward => '127.0.0.1:7897 · 本地 SOCKS5 转发',
  };

  void _selectMode(_ProxyMode64 mode) {
    setState(() {
      _session.mode = mode;
      _session.running = mode != _ProxyMode64.direct;
      _singboxExpanded = mode == _ProxyMode64.singboxLoopback;
    });
    widget.onToast('已切换工作模式 · $_endpointLabel');
  }

  Widget _heroStatusCard(BuildContext context, _ProxyNode64 node) {
    final tokens = PureLiveTokens64.of(context);
    return _pxCard(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _pxPill(
                context,
                '零 Android VpnService 冲突（可与 v2rayNG / Clash 共存）',
                key: const ValueKey('proxy-hub-zero-vpn-conflict'),
                icon: Icons.verified_user_outlined,
                maxLines: 2,
                foreground: tokens.success,
                background: tokens.success.withValues(
                  alpha: tokens.isDark ? 0.16 : 0.10,
                ),
                borderColor: tokens.success.withValues(alpha: 0.34),
              ),
              _pxPill(
                context,
                _endpointLabel,
                icon: Icons.lan_outlined,
                foreground: tokens.onAccentSoft,
                background: tokens.accentSoft,
              ),
            ],
          ),
          if (_singboxExpanded && _mode == _ProxyMode64.singboxLoopback) ...[
            const SizedBox(height: 10),
            DecoratedBox(
              key: const ValueKey('proxy-hub-singbox-banner'),
              decoration: ShapeDecoration(
                color: tokens.accentSoft,
                shape: SurfaceScale64.squircle(
                  12,
                  side: BorderSide(
                    color: tokens.accent.withValues(alpha: 0.36),
                    width: tokens.borderWidth,
                  ),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 9,
                ),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _session.running
                              ? Icons.play_circle_filled_rounded
                              : Icons.pause_circle_filled_rounded,
                          size: 18,
                          color: _session.running
                              ? tokens.success
                              : tokens.warning,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            _session.running
                                ? 'sing-box 环回运行中 · 127.0.0.1:17890 · 0 TUN'
                                : 'sing-box 本地监听已停止',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: tokens.onAccentSoft,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    OutlinedButton(
                      key: const ValueKey('proxy-hub-singbox-toggle'),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: tokens.onAccentSoft,
                        side: BorderSide(
                          color: tokens.accent.withValues(alpha: 0.45),
                        ),
                        shape: SurfaceScale64.squircle(9),
                      ),
                      onPressed: () {
                        setState(() => _session.running = !_session.running);
                        widget.onToast(
                          _session.running
                              ? '已启动内置 sing-box 本地监听'
                              : '已停止内置 sing-box 本地监听',
                        );
                      },
                      child: Text(
                        _session.running ? '停止服务' : '启动服务',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ] else if (_mode == _ProxyMode64.clashBridge) ...[
            const SizedBox(height: 10),
            DecoratedBox(
              key: const ValueKey('proxy-hub-bridge-banner'),
              decoration: ShapeDecoration(
                color: tokens.surfaceSecondary,
                shape: SurfaceScale64.squircle(
                  12,
                  side: BorderSide(
                    color: tokens.accent.withValues(alpha: 0.34),
                    width: tokens.borderWidth,
                  ),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.sync_alt_rounded,
                      size: 17,
                      color: tokens.accent,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        'Clash API 桥接已连通 · 127.0.0.1:9090 · 策略组 Proxy',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: tokens.ink,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 16,
            runSpacing: 10,
            children: [
              _metricTile(
                context,
                label: '当前节点',
                valueWidget: Text(
                  _enabled ? '${node.name} · ${node.protocol}' : '代理已关闭',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: tokens.ink,
                  ),
                ),
              ),
              _metricTile(
                context,
                label: '直播延迟',
                valueWidget: NumberFlow64(
                  text: _enabled ? '${node.latencyMs} ms' : '--',
                  throttle: Duration.zero,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: tokens.success,
                  ),
                ),
              ),
              _metricTile(
                context,
                label: '实测吞吐',
                valueWidget: NumberFlow64(
                  text: _enabled ? '${node.mbps} Mbps' : '--',
                  throttle: Duration.zero,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: tokens.accent,
                  ),
                ),
              ),
              _metricTile(
                context,
                label: '可用节点',
                valueWidget: NumberFlow64(
                  text: '${_tokyoNodes + _sgNodes} 个',
                  throttle: Duration.zero,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: tokens.ink,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _metricTile(
    BuildContext context, {
    required String label,
    required Widget valueWidget,
  }) {
    final tokens = PureLiveTokens64.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: TextStyle(fontSize: 11.5, color: tokens.inkMuted)),
        const SizedBox(height: 2),
        valueWidget,
      ],
    );
  }

  Widget _modeSwitcherCard(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    const items = [
      (
        _ProxyMode64.singboxLoopback,
        ValueKey('proxy-mode-singbox'),
        '内置 sing-box 环回 127.0.0.1',
        '零 TUN / 零 VpnService 抢占，应用内独立运行 VLESS-Reality / Hy2 / TUIC',
        Icons.hub_outlined,
      ),
      (
        _ProxyMode64.clashBridge,
        ValueKey('proxy-mode-clash'),
        'Clash API 桥接',
        '直连本机 FlClash / Clash Meta / Mihomo 控制口，复用外部节点组',
        Icons.sync_alt_rounded,
      ),
      (
        _ProxyMode64.localForward,
        ValueKey('proxy-mode-forward'),
        '本地端口转发',
        '仅通过本机 SOCKS5 / HTTP 端口转发海外直播流，国内全直连',
        Icons.router_outlined,
      ),
      (
        _ProxyMode64.direct,
        ValueKey('proxy-mode-direct'),
        '全局直连',
        '关闭代理，所有平台直接连接',
        Icons.bolt_rounded,
      ),
    ];

    return _pxCard(
      context,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (idx, item) in items.indexed) ...[
            if (idx > 0)
              Divider(
                indent: 50,
                height: 1,
                thickness: tokens.borderWidth,
                color: tokens.hairline,
              ),
            InkWell(
              key: item.$2,
              onTap: () => _selectMode(item.$1),
              child: ColoredBox(
                color: _mode == item.$1
                    ? tokens.accentSoft
                    : Colors.transparent,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        _mode == item.$1 ? Icons.check_circle_rounded : item.$5,
                        size: 20,
                        color: _mode == item.$1
                            ? tokens.accent
                            : tokens.inkMuted,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.$3,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: _mode == item.$1
                                    ? tokens.onAccentSoft
                                    : tokens.ink,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              item.$4,
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.38,
                                color: tokens.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _subscriptionsCard(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    Widget subRow({
      required String keyId,
      required String name,
      required String meta,
      required int count,
      required VoidCallback onRefreshed,
    }) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            DecoratedBox(
              decoration: ShapeDecoration(
                color: tokens.accentSoft,
                shape: SurfaceScale64.squircle(10),
              ),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Icon(
                  Icons.rss_feed_rounded,
                  size: 18,
                  color: tokens.accent,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: tokens.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$meta · $count 节点',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: tokens.inkMuted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            AsyncActionButton64(
              key: ValueKey('proxy-sub-refresh-$keyId'),
              icon: Icons.refresh_rounded,
              tooltip: '刷新 $name',
              reboundOnDone: true,
              doneResetDuration: const Duration(milliseconds: 700),
              onAction: () async {
                onRefreshed();
                widget.onToast('已刷新订阅 $name');
                return true;
              },
            ),
          ],
        ),
      );
    }

    return _pxCard(
      context,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          subRow(
            keyId: 'tokyo',
            name: 'Sub-Tokyo-JP',
            meta: 'Reality / Hysteria2 · 刚刚更新',
            count: _tokyoNodes,
            onRefreshed: () => setState(() => _tokyoNodes = _tokyoNodes == 18 ? 20 : 18),
          ),
          Divider(
            indent: 50,
            height: 1,
            thickness: tokens.borderWidth,
            color: tokens.hairline,
          ),
          subRow(
            keyId: 'sg',
            name: 'Sub-SG-Edge',
            meta: 'TUIC v5 / Trojan · 5 分钟前',
            count: _sgNodes,
            onRefreshed: () => setState(() => _sgNodes = _sgNodes == 12 ? 14 : 12),
          ),
          Divider(
            indent: 50,
            height: 1,
            thickness: tokens.borderWidth,
            color: tokens.hairline,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SingleCursorTabBar64(
                    style: CursorBarStyle64.capsule,
                    compact: true,
                    height: 36,
                    selectedIndex: _session.strategy,
                    onSelect: (i) {
                      setState(() => _session.strategy = i);
                      widget.onToast(
                        '选优策略 · ${const ['智能综合', '最佳延迟', '最佳速度'][i]}',
                      );
                    },
                    items: const [
                      CursorTabItem64(id: 'bal', label: '智能综合'),
                      CursorTabItem64(id: 'lat', label: '最佳延迟'),
                      CursorTabItem64(id: 'spd', label: '最佳速度'),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(
                    '断流自动切换最优节点',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.ink,
                    ),
                  ),
                  subtitle: Text(
                    '缓冲超时或 403 时自动切换下一可用高速节点',
                    style: TextStyle(fontSize: 12, color: tokens.inkMuted),
                  ),
                  value: _autoFailover,
                  onChanged: (v) => setState(() => _autoFailover = v),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _splitRoutingCard(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final overseasCount = 16 - (_overseasSites64.length - _overseasSites64.where(_proxiedSites.contains).length);
    final domesticDirectCount = 18 - _domesticSites64.where(_proxiedSites.contains).length;

    Widget chip(String site) {
      final viaProxy = _enabled && _proxiedSites.contains(site);
      return FilterChip(
        key: ValueKey('proxy-site-$site'),
        selected: viaProxy,
        showCheckmark: false,
        avatar: Icon(
          viaProxy ? Icons.public_rounded : Icons.bolt_rounded,
          size: 15,
          color: viaProxy ? tokens.accent : tokens.success,
        ),
        label: Text(
          '$site · ${viaProxy ? '代理' : '直连'}',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: viaProxy ? tokens.onAccentSoft : tokens.ink,
          ),
        ),
        selectedColor: tokens.accentSoft,
        backgroundColor: tokens.surfaceSecondary,
        side: BorderSide(
          color: viaProxy
              ? tokens.accent.withValues(alpha: 0.35)
              : tokens.cardHairline,
          width: tokens.borderWidth,
        ),
        onSelected: !_enabled ? null : (v) {
          setState(() {
            if (v) {
              _proxiedSites.add(site);
            } else {
              _proxiedSites.remove(site);
            }
          });
          widget.onToast('$site 已切换为${v ? '走代理' : '国内直连'}');
        },
      );
    }

    return _pxCard(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '智能分流规则（16 海外 / 18 国内）',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: tokens.ink,
                ),
              ),
              _pxPill(
                context,
                _enabled ? '$overseasCount 代理 · $domesticDirectCount 直连' : '0 代理 · 34 直连',
                foreground: tokens.onAccentSoft,
                background: tokens.accentSoft,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '海外平台（默认走代理）',
            style: TextStyle(fontSize: 12, color: tokens.inkMuted),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final s in _overseasSites64) chip(s),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '国内平台（默认直连，零绕路）',
            style: TextStyle(fontSize: 12, color: tokens.inkMuted),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final s in _domesticSites64) chip(s),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    return Scaffold(
      backgroundColor: tokens.canvas,
      body: _pxBody([
          _pxHeader(
            context,
            title: '代理订阅与智能选优',
            subtitle: _endpointLabel,
            onBack: widget.onBack,
            actions: [
              TextButton.icon(
                key: const ValueKey('proxy-hub-open-nodes'),
                onPressed: () => widget.onNavigate('proxy.nodes'),
                icon: const Icon(Icons.speed_rounded, size: 17),
                label: const Text('节点测速'),
              ),
            ],
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final twoCol = constraints.maxWidth >= 760;
                final leftCol = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ValueListenableBuilder(
                      valueListenable: _session.selected,
                      builder: (ctx, node, _) => _heroStatusCard(ctx, node),
                    ),
                    const SizedBox(height: 12),
                    _modeSwitcherCard(context),
                  ],
                );
                final rightCol = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _subscriptionsCard(context),
                    const SizedBox(height: 12),
                    _splitRoutingCard(context),
                  ],
                );
                return ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    if (twoCol)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: leftCol),
                          const SizedBox(width: 14),
                          Expanded(child: rightCol),
                        ],
                      )
                    else ...[
                      leftCol,
                      const SizedBox(height: 12),
                      rightCol,
                    ],
                  ],
                );
              },
            ),
          ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// 2. proxy.nodes — 订阅节点与三阶段直播测速
// ---------------------------------------------------------------------------

class _ProxyNodesView64 extends StatefulWidget {
  const _ProxyNodesView64({
    required this.spec,
    required this.onBack,
    required this.onNavigate,
    required this.onToast,
  });

  final SurfaceSpec64 spec;
  final VoidCallback onBack;
  final ValueChanged<String> onNavigate;
  final ValueChanged<String> onToast;

  @override
  State<_ProxyNodesView64> createState() => _ProxyNodesView64State();
}

class _ProxyNodesView64State extends State<_ProxyNodesView64> {
  static const _regions = [
    ('ALL', '全部'),
    ('JP', '日本'),
    ('SG', '新加坡'),
    ('HK', '香港'),
    ('TW', '台湾'),
    ('US', '美国'),
  ];

  late final _session = _proxySession(context);
  List<_ProxyNode64> get _nodes => _session.nodes;
  int _completed = 0;
  int _regionIndex = 0;
  String get _activeNodeId => _session.selected.value.id;
  late int _probeStage; // 0: 连通初筛, 1: 平台解锁探测, 2: 流媒体吞吐评分
  late bool _probingActive;
  int _sweepCount = 0;
  int _probeRunId = 0;

  void _syncFromStage(String stage) {
    _probeRunId++;
    _probingActive = stage == 'probing';
    _probeStage = _probingActive ? 1 : 3;
    _completed = _probingActive ? _nodes.length * 2 ~/ 3 : 0;
  }

  @override
  void initState() {
    super.initState();
    _syncFromStage(widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant _ProxyNodesView64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage) {
      _syncFromStage(widget.spec.stage);
    }
  }

  Future<bool> _sweepAll() async {
    final runId = ++_probeRunId;
    setState(() {
      _probingActive = true;
      _probeStage = _completed = 0;
    });
    for (var step = 1; step <= 3 * _nodes.length; step++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
      if (!mounted || runId != _probeRunId) return false;
      setState(() {
        _probeStage = step ~/ _nodes.length;
        _completed = step % _nodes.length;
      });
    }
    setState(() {
      _sweepCount++;
      _probingActive = false;
      final updated = [
        for (final (i, n) in _nodes.indexed)
          n.copyWith(
            latencyMs: (n.latencyMs + ((_sweepCount + i).isEven ? -4 : 3)).clamp(18, 220),
            mbps: (n.mbps + ((_sweepCount + i).isEven ? 12 : -6)).clamp(64, 320),
          ),
      ];
      _session.nodes = updated;
      _session.selected.value = updated.firstWhere((n) => n.id == _activeNodeId);
    });
    widget.onToast('三阶段测速完成 · 已按当前策略重排');
    return true;
  }

  Widget _pipelineBanner(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    const stages = [
      ('1', '连通初筛'),
      ('2', '平台解锁探测'),
      ('3', '流媒体吞吐评分'),
    ];
    return _pxCard(
      context,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final (i, s) in stages.indexed) ...[
                if (i > 0)
                  Icon(
                    Icons.arrow_forward_rounded,
                    size: 14,
                    color: tokens.inkSubtle,
                  ),
                _pxPill(
                  context,
                  '${s.$1}.${s.$2}',
                  icon: i < _probeStage
                      ? Icons.check_circle_rounded
                      : (_probingActive && i == _probeStage
                            ? Icons.radar_rounded
                            : Icons.radio_button_unchecked_rounded),
                  foreground: _probingActive && i == _probeStage
                      ? tokens.onAccentSoft
                      : (i < _probeStage ? tokens.success : tokens.inkMuted),
                  background: _probingActive && i == _probeStage
                      ? tokens.accentSoft
                      : tokens.surfaceSecondary,
                  borderColor: _probingActive && i == _probeStage
                      ? tokens.accent.withValues(alpha: 0.36)
                      : tokens.cardHairline,
                ),
              ],
            ],
          ),
          if (!_probingActive)
            Text(_probeStage == stages.length ? '全部完成' : '已取消'),
          if (_probingActive) ...[
            const SizedBox(height: 10),
            DecoratedBox(
              key: const ValueKey('proxy-nodes-probing-banner'),
              decoration: ShapeDecoration(
                color: tokens.accentSoft,
                shape: SurfaceScale64.squircle(
                  10,
                  side: BorderSide(
                    color: tokens.accent.withValues(alpha: 0.34),
                    width: tokens.borderWidth,
                  ),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '三阶段探测进行中 (${_probeStage + 1}/${stages.length}) · '
                          '${stages[_probeStage].$2} · $_completed/${_nodes.length} 节点',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: tokens.onAccentSoft,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        TextButton(
                          key: const ValueKey('proxy-nodes-stop-probe-btn'),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          onPressed: () {
                            _probeRunId++;
                            setState(() => _probingActive = false);
                            widget.onToast('已停止探测 · 保留当前节点排序');
                          },
                          child: const Text('停止探测', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(
                      value: (_probeStage + _completed / _nodes.length) / stages.length,
                      minHeight: 5,
                      color: tokens.accent,
                      backgroundColor: tokens.surface,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _nodeCard(BuildContext context, _ProxyNode64 node) {
    final tokens = PureLiveTokens64.of(context);
    final active = node.id == _activeNodeId;
    final latencyColor = node.latencyMs <= 60
        ? tokens.success
        : (node.latencyMs <= 110 ? tokens.warning : tokens.danger);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: active ? tokens.accentSoft : tokens.surface,
        shape: SurfaceScale64.squircle(
          14,
          side: BorderSide(
            color: active ? tokens.accent : tokens.cardHairline,
            width: active ? 1.4 : tokens.borderWidth,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('proxy-node-${node.id}'),
          onTap: () {
            setState(() => _session.selected.value = node);
            widget.onToast('已切换节点 · ${node.name} (${node.latencyMs}ms)');
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      active
                          ? Icons.check_circle_rounded
                          : Icons.public_rounded,
                      size: 19,
                      color: active ? tokens.accent : tokens.inkMuted,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        node.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: active ? tokens.onAccentSoft : tokens.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    NumberFlow64(
                      text: '${node.latencyMs} ms',
                      throttle: Duration.zero,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: latencyColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _pxPill(
                      context,
                      node.protocol,
                      foreground: tokens.onAccentSoft,
                      background: tokens.surfaceSecondary,
                      borderColor: tokens.cardHairline,
                    ),
                    NumberFlow64(
                      text: '${node.mbps} Mbps',
                      throttle: Duration.zero,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkMuted,
                      ),
                    ),
                    for (final site in node.unlocks)
                      _pxPill(
                        context,
                        '$site ✓',
                        foreground: tokens.success,
                        background: tokens.success.withValues(
                          alpha: tokens.isDark ? 0.14 : 0.09,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final selectedCode = _regions[_regionIndex].$1;
    final visible = _session.ranked.where(
      (n) => selectedCode == 'ALL' || n.regionCode == selectedCode,
    );

    return Scaffold(
      backgroundColor: tokens.canvas,
      body: _pxBody([
          _pxHeader(
            context,
            title: '订阅节点与三阶段直播测速',
            subtitle: '已选 $_activeNodeId · 吞吐与解锁实时评分',
            onBack: widget.onBack,
            actions: [
              AsyncActionButton64(
                key: const ValueKey('proxy-nodes-sweep-btn'),
                icon: Icons.speed_rounded,
                label: '全部测速',
                doneLabel: '已完成',
                reboundOnDone: true,
                doneResetDuration: const Duration(milliseconds: 800),
                backgroundColor: tokens.accentSoft,
                color: tokens.onAccentSoft,
                onAction: _sweepAll,
              ),
            ],
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(14),
              children: [
                _pipelineBanner(context),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SingleCursorTabBar64(
                    style: CursorBarStyle64.capsule,
                    compact: true,
                    height: 38,
                    selectedIndex: _regionIndex,
                    onSelect: (i) => setState(() => _regionIndex = i),
                    items: [
                      for (final r in _regions)
                        CursorTabItem64(
                          id: r.$1,
                          key: ValueKey('proxy-region-${r.$1}'),
                          label: r.$2,
                          badgeCount: r.$1 == 'ALL'
                              ? _nodes.length
                              : _nodes.where((n) => n.regionCode == r.$1).length,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                for (final node in visible) _nodeCard(context, node),
              ],
            ),
          ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// 3. proxy.room_sheet — 直播间快捷换节点面板与 VPN HUD
// ---------------------------------------------------------------------------

class _ProxyRoomSheetView64 extends StatefulWidget {
  const _ProxyRoomSheetView64({
    required this.spec,
    required this.onBack,
    required this.onNavigate,
    required this.onToast,
  });

  final SurfaceSpec64 spec;
  final VoidCallback onBack;
  final ValueChanged<String> onNavigate;
  final ValueChanged<String> onToast;

  @override
  State<_ProxyRoomSheetView64> createState() => _ProxyRoomSheetView64State();
}

class _ProxyRoomSheetView64State extends State<_ProxyRoomSheetView64> {
  late final _session = _proxySession(context);
  final _failed = <String>{};
  late _ProxyNode64 _failedFrom;
  bool _overseasProxyRule = true;
  late bool _overVideoCompact;
  late bool _failoverActive;

  void _syncFromStage(String stage) {
    _overVideoCompact = stage == 'overvideo';
    _failed.clear();
    _failedFrom = _active;
    _overseasProxyRule = _session.mode != _ProxyMode64.direct &&
        _session.running &&
        _session.proxiedSites.contains('Twitch');
    _failoverActive = stage == 'failover' && _overseasProxyRule && _switchBest();
  }

  @override
  void initState() {
    super.initState();
    _syncFromStage(widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant _ProxyRoomSheetView64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage) {
      _syncFromStage(widget.spec.stage);
    }
  }

  _ProxyNode64 get _active => _session.selected.value;

  bool _switchBest() {
    _failed.add(_active.id);
    final best = _session.ranked.where((n) =>
        !_failed.contains(n.id) && n.latencyMs > 0 && n.mbps > 0 &&
        n.unlocks.contains('Twitch')).firstOrNull;
    if (best == null) return false;
    _failedFrom = _active;
    _session.selected.value = best;
    return true;
  }

  Future<bool> _failoverBest() async {
    if (_session.mode == _ProxyMode64.direct || !_session.running) {
      widget.onToast('代理未启用，请先在代理中心开启节点');
      return false;
    }
    if (!_switchBest()) {
      widget.onToast('没有其他可用的 Twitch 节点');
      return false;
    }
    setState(() {
      _session.proxiedSites.add('Twitch');
      _overseasProxyRule = true;
      _failoverActive = true;
    });
    widget.onToast('断流秒切最优节点 · ${_active.name} (${_active.latencyMs}ms)');
    return true;
  }

  Widget _videoBackdrop(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final protoShort = _active.protocol.contains('Reality')
        ? 'Reality'
        : _active.protocol;
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0D1526), Color(0xFF1A2540), Color(0xFF090D16)],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.live_tv_rounded,
                  size: 34,
                  color: Colors.white.withValues(alpha: 0.72),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Twitch · Tokyo Night Walk 1080P60',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            top: 10,
            left: 8,
            right: 10,
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: '返回',
                      onPressed: widget.onBack,
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xA30B0F18),
                      ),
                      icon: const Icon(
                        Icons.arrow_back_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      onTap: () {
                        setState(() {
                          _overseasProxyRule = !_overseasProxyRule;
                          if (!_overseasProxyRule) _failoverActive = false;
                        });
                        widget.onToast(
                          _overseasProxyRule ? '当前直播间走海外代理' : '当前直播间已切国内直连',
                        );
                      },
                      child: _pxPill(
                        context,
                        _overseasProxyRule ? '海外代理' : '国内直连',
                        icon: _overseasProxyRule
                            ? Icons.public_rounded
                            : Icons.bolt_rounded,
                        foreground: Colors.white,
                        background: _overseasProxyRule
                            ? tokens.accent.withValues(alpha: 0.88)
                            : tokens.success.withValues(alpha: 0.85),
                      ),
                    ),
                  ],
                ),
                LiquidGlassSurface64(
                  key: const ValueKey('proxy-room-hud'),
                  overVideo: true,
                  borderRadius: 12,
                  tintColor: const Color(0xCC0D111A),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _failoverActive
                                ? tokens.warning
                                : tokens.success,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          !_overseasProxyRule
                              ? '直连 '
                              : (_failoverActive ? '备用 ' : 'VPN '),
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        NumberFlow64(
                          text: _overseasProxyRule ? '${_active.latencyMs}ms' : '0ms',
                          throttle: Duration.zero,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Flexible(
                          child: Text(
                            _overseasProxyRule
                                ? ' · ${_active.name} · $protoShort'
                                : ' · 国内直连 · 零代理开销',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_overVideoCompact)
            Positioned(
              left: 10,
              right: 10,
              bottom: 10,
              child: LiquidGlassSurface64(
                key: const ValueKey('proxy-room-overvideo-banner'),
                overVideo: true,
                borderRadius: 12,
                tintColor: const Color(0xD40A0E17),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 18,
                      ),
                      const SizedBox(width: 6),
                      const Expanded(
                        child: Text(
                          '播放中切换线路 · 画面保持解码不中断 · 静态磨砂保护',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      _pxPill(
                        context,
                        'LIVE',
                        foreground: Colors.white,
                        background: tokens.liveDot,
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _choiceRow(
    BuildContext context, {
    required String title,
    required IconData icon,
    required VoidCallback onTap,
    Key? key,
    String? subtitle,
    bool active = false,
    bool next = false,
  }) {
    final tokens = PureLiveTokens64.of(context);
    final tv = widget.spec.tv;
    final tileShape = SurfaceScale64.squircle(
      14,
      side: BorderSide(
        color: active
            ? tokens.accent.withValues(alpha: tokens.isDark ? 0.38 : 0.30)
            : tokens.cardHairline.withValues(alpha: 0.72),
        width: tokens.borderWidth,
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Material(
        color: active ? tokens.accentSoft : tokens.surface,
        shape: tileShape,
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: key,
          minTileHeight: tv ? 62 : 52,
          shape: tileShape,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          minLeadingWidth: 23,
          horizontalTitleGap: 10,
          leading: Icon(
            icon,
            color: active ? tokens.accent : tokens.inkMuted,
            size: tv ? 24 : 20,
          ),
          title: Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: tv ? 19 : 14,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
              color: active ? tokens.onAccentSoft : tokens.ink,
              height: 1.35,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          subtitle: subtitle == null
              ? null
              : Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: tv ? 14.5 : 12,
                    color: tokens.inkMuted,
                    height: 1.3,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
          trailing: next
              ? Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: tokens.inkSubtle,
                )
              : active
              ? Icon(Icons.check_rounded, color: tokens.accent, size: 19)
              : null,
          onTap: onTap,
        ),
      ),
    );
  }

  Widget _switcherSheet(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final tv = widget.spec.tv;
    final currentLabel = _overseasProxyRule
        ? '${_active.name} · ${_active.latencyMs}ms'
        : '直连';
    return Column(
      children: [
        PanelTitle64('代理节点', close: widget.onBack),
        Divider(
          height: 1,
          thickness: tokens.borderWidth,
          color: tokens.hairline,
        ),
        Expanded(
          child: ListView(
            primary: false,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
            children: [
              if (_failoverActive) ...[
                DecoratedBox(
                  key: const ValueKey('proxy-room-failover-banner'),
                  decoration: ShapeDecoration(
                    color: tokens.warning.withValues(
                      alpha: tokens.isDark ? 0.18 : 0.11,
                    ),
                    shape: SurfaceScale64.squircle(
                      12,
                      side: BorderSide(
                        color: tokens.warning.withValues(alpha: 0.45),
                        width: tokens.borderWidth,
                      ),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.warning_amber_rounded,
                              size: 18,
                              color: tokens.warning,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '原线路 ${_failedFrom.name} 故障 · 已切备用 ${_active.name} (${_active.latencyMs}ms)',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.ink,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                shape: SurfaceScale64.squircle(9),
                              ),
                              onPressed: () {
                                setState(() {
                                  _failed.remove(_failedFrom.id);
                                  _session.selected.value = _failedFrom;
                                  _failoverActive = false;
                                });
                                widget.onToast(
                                  '已重试原节点 ${_failedFrom.name}',
                                );
                              },
                              child: const Text(
                                '重试原节点',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                            OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                shape: SurfaceScale64.squircle(9),
                              ),
                              onPressed: () {
                                setState(() {
                                  _overseasProxyRule = false;
                                  _failoverActive = false;
                                });
                                widget.onToast('当前直播间已恢复国内直连');
                              },
                              child: const Text(
                                '恢复直连',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              _choiceRow(
                context,
                key: const ValueKey('proxy-room-rule-toggle'),
                title: _overseasProxyRule ? '海外代理分流 · 已启用' : '国内直连 · 零代理开销',
                icon: _overseasProxyRule
                    ? Icons.public_rounded
                    : Icons.bolt_rounded,
                subtitle: '切换当前直播间代理/直连策略',
                active: _overseasProxyRule,
                onTap: () {
                  setState(() {
                    _overseasProxyRule = !_overseasProxyRule;
                    if (!_overseasProxyRule) _failoverActive = false;
                  });
                  widget.onToast(
                    _overseasProxyRule ? '当前直播间走海外代理' : '当前直播间已切国内直连',
                  );
                },
              ),
              _choiceRow(
                context,
                key: const ValueKey('proxy-room-failover-btn'),
                title: '断流秒切最优节点',
                icon: Icons.flash_on_rounded,
                subtitle: '当前 $currentLabel',
                onTap: _failoverBest,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 6, 6),
                child: Text(
                  '快捷节点',
                  style: TextStyle(
                    fontSize: tv ? 16 : 12,
                    fontWeight: FontWeight.w700,
                    color: tokens.accent,
                  ),
                ),
              ),
              for (final node in _session.ranked.where((n) => n.unlocks.contains('Twitch')).take(3))
                _choiceRow(
                  context,
                  key: ValueKey('proxy-room-node-${node.id}'),
                  title: '${node.name} · ${node.latencyMs}ms',
                  icon: Icons.vpn_lock_rounded,
                  subtitle: '${node.protocol} · ${node.mbps} Mbps',
                  active: _overseasProxyRule && node.id == _active.id,
                  onTap: () {
                    if (_session.mode == _ProxyMode64.direct || !_session.running) {
                      widget.onToast('代理未启用，请先在代理中心开启节点');
                      return;
                    }
                    setState(() {
                      _failed.remove(node.id);
                      _session.proxiedSites.add('Twitch');
                      _session.selected.value = node;
                      _overseasProxyRule = true;
                      _failoverActive = false;
                    });
                    widget.onToast('已切换至 ${node.name} 并重连画面');
                  },
                ),
              _choiceRow(
                context,
                key: const ValueKey('proxy-room-node-direct'),
                title: '直连',
                icon: Icons.bolt_rounded,
                subtitle: '国内平台零代理开销',
                active: !_overseasProxyRule,
                onTap: () {
                  setState(() {
                    _session.proxiedSites.remove('Twitch');
                    _overseasProxyRule = false;
                    _failoverActive = false;
                  });
                  widget.onToast('当前直播间已切国内直连');
                },
              ),
              _choiceRow(
                context,
                key: const ValueKey('proxy-room-open-hub'),
                title: '完整代理中心与分流规则',
                icon: Icons.tune_rounded,
                next: true,
                onTap: () => widget.onNavigate('proxy.hub'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    return Scaffold(
      backgroundColor: tokens.canvas,
      body: LayoutBuilder(
        builder: (context, bounds) {
          final available = bounds.biggest;
          final tv = widget.spec.tv;
          final wide = PanelGeometry64.side(available);
          final panelRect = PanelGeometry64.bounds(
            available,
            PanelMode64.conversation,
            tv: tv,
            left: false,
            preferredWidth: tv ? 430.0 : (wide ? 360.0 : null),
            videoEnd: !wide && !tv ? available.width * 9 / 16 + 60.0 : null,
          );
          final side = panelRect.width < available.width;
          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                right: side ? available.width - panelRect.left : 0,
                bottom: side ? 0 : panelRect.height,
                child: _videoBackdrop(context),
              ),
              const IgnorePointer(child: ColoredBox(color: Color(0x14050810))),
              Positioned.fromRect(
                rect: panelRect,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 1.0, end: 0.0),
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 215),
                  curve: Curves.easeOutCubic,
                  builder: (_, offset, child) => FractionalTranslation(
                    translation: side ? Offset(offset, 0) : Offset(0, offset),
                    child: child,
                  ),
                  child: SurfacePanel64(
                    bounds: panelRect,
                    available: available,
                    tv: tv,
                    compact: false,
                    grouped: true,
                    child: _switcherSheet(context),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 4. proxy.tv — Android TV 代理订阅中心 (10-foot Dark Cinema)
// ---------------------------------------------------------------------------

class _ProxyTvView64 extends StatefulWidget {
  const _ProxyTvView64({
    required this.spec,
    required this.onBack,
    required this.onNavigate,
    required this.onToast,
  });

  final SurfaceSpec64 spec;
  final VoidCallback onBack;
  final ValueChanged<String> onNavigate;
  final ValueChanged<String> onToast;

  @override
  State<_ProxyTvView64> createState() => _ProxyTvView64State();
}

enum _ProxyTvTab64 { overview, nodes, routing }

class _ProxyTvView64State extends State<_ProxyTvView64> {
  late _ProxyTvTab64 _tab;
  int _column = 1; // 0 = left mode/subscription rail, 1 = right panel
  bool _topTabFocused = false;
  int _railFocus = 0;
  late int _nodeFocus;
  int _routingFocus = 0;
  int _activeNodeIdx = 0;
  int _activeSubIdx = 0;
  final Set<int> _enabledRoutes = {0, 1, 2};

  static const _railItems = [
    ('内置 sing-box · 环回模式', '零 Android VpnService 冲突'),
    ('Sub-Tokyo-JP', '18 节点 · Reality / Hysteria2'),
    ('Sub-SG-Edge', '12 节点 · TUIC v5 / Trojan'),
  ];

  static const _routingRules = [
    ('海外直播流走代理', 'Twitch / YouTube / CHZZK / SOOP 视频分片'),
    ('海外弹幕与聊天通道', 'WebSocket 实时弹幕低抖动保持连接'),
    ('平台接口与封面解析', '房间状态、开播通知与缩略图加速'),
    ('国内直播平台直连', '哔哩哔哩 / 斗鱼 / 虎牙 / 抖音零绕路'),
  ];

  void _syncFromStage(String stage) {
    _tab = switch (stage) {
      'nodes' => _ProxyTvTab64.nodes,
      'routing' => _ProxyTvTab64.routing,
      _ => _ProxyTvTab64.overview,
    };
    _column = 1;
    _activeNodeIdx = 0;
    _nodeFocus = _tab == _ProxyTvTab64.nodes ? 1 : 0;
    _routingFocus = 0;
  }

  @override
  void initState() {
    super.initState();
    _syncFromStage(widget.spec.stage);
  }

  @override
  void didUpdateWidget(covariant _ProxyTvView64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.stage != widget.spec.stage) {
      _syncFromStage(widget.spec.stage);
    }
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (_topTabFocused) {
      if (key == LogicalKeyboardKey.arrowLeft ||
          key == LogicalKeyboardKey.arrowRight) {
        final idx = _ProxyTvTab64.values.indexOf(_tab);
        final delta = key == LogicalKeyboardKey.arrowLeft ? -1 : 1;
        final next = (idx + delta).clamp(0, _ProxyTvTab64.values.length - 1);
        setState(() => _tab = _ProxyTvTab64.values[next]);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowDown ||
          key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.select) {
        setState(() => _topTabFocused = false);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      setState(() => _column = 0);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      setState(() => _column = 1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      setState(() {
        if (_column == 0) {
          if (_railFocus == 0) {
            _topTabFocused = true;
          } else {
            _railFocus--;
          }
        } else if (_tab == _ProxyTvTab64.routing) {
          if (_routingFocus == 0) {
            _topTabFocused = true;
          } else {
            _routingFocus--;
          }
        } else {
          if (_nodeFocus == 0) {
            _topTabFocused = true;
          } else {
            _nodeFocus--;
          }
        }
      });
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      setState(() {
        if (_column == 0) {
          _railFocus = (_railFocus + 1).clamp(0, _railItems.length - 1);
        } else if (_tab == _ProxyTvTab64.routing) {
          _routingFocus = (_routingFocus + 1).clamp(0, _routingRules.length - 1);
        } else {
          _nodeFocus = (_nodeFocus + 1).clamp(0, 3);
        }
      });
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.space) {
      if (_column == 0) {
        setState(() => _activeSubIdx = _railFocus);
        widget.onToast('TV 已选中 ${_railItems[_railFocus].$1}');
      } else if (_tab == _ProxyTvTab64.routing) {
        setState(() {
          if (_enabledRoutes.contains(_routingFocus)) {
            _enabledRoutes.remove(_routingFocus);
          } else {
            _enabledRoutes.add(_routingFocus);
          }
        });
        widget.onToast(
          'TV 分流规则已更新 · ${_routingRules[_routingFocus].$1}',
        );
      } else {
        setState(() => _activeNodeIdx = _nodeFocus);
        widget.onToast('TV 已切换节点 ${_defaultProxyNodes64[_nodeFocus].name}');
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _tvCard({
    required BuildContext context,
    required Key key,
    required bool focused,
    required bool active,
    required VoidCallback onTap,
    required Widget child,
    required PureLiveTokens64 tokens,
  }) {
    final cfg = InteractionConfig64.of(context);
    final policy = MotionPolicy64(
      profile: cfg.motionProfile,
      reducedMotion: cfg.reducedMotion,
      tickerEnabled: TickerMode.valuesOf(context).enabled,
    );
    return GestureDetector(
      key: key,
      onTap: onTap,
      child: AnimatedContainer(
        duration: policy.resolveDuration(const Duration(milliseconds: 120)),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        decoration: ShapeDecoration(
          color: active ? const Color(0xFF1A2945) : const Color(0xFF141822),
          shape: SurfaceScale64.squircle(
            16,
            side: BorderSide(
              color: focused
                  ? Colors.white
                  : (active
                        ? tokens.accent.withValues(alpha: 0.7)
                        : const Color(0xFF283042)),
              width: focused ? 2.4 : 1.0,
            ),
          ),
          shadows: focused
              ? [
                  BoxShadow(
                    color: tokens.accent.withValues(alpha: 0.52),
                    blurRadius: 16,
                    spreadRadius: 1,
                  ),
                ]
              : const [],
        ),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.resolve(
      brightness: Brightness.dark,
      oled: false,
      television: true,
    );
    final activeNode = _defaultProxyNodes64[_activeNodeIdx];

    final inheritedFont = Theme.of(context).textTheme.bodyMedium?.fontFamily;
    return Theme(
      data: AstraTheme.build(
        brightness: Brightness.dark,
        television: true,
        fontFamily: inheritedFont,
      ),
      child: Focus(
        autofocus: true,
        onKeyEvent: _handleKey,
        child: Material(
        color: const Color(0xFF0A0D14),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LayoutBuilder(
                  builder: (context, hdrBounds) {
                    final compactHdr = hdrBounds.maxWidth < 560;
                    final statusPill = _pxPill(
                      context,
                      compactHdr
                          ? '${activeNode.name} · ${activeNode.latencyMs}ms'
                          : '127.0.0.1:17890 · ${activeNode.name} · ${activeNode.latencyMs}ms',
                      foreground: Colors.white,
                      background: const Color(0xFF1A2945),
                      borderColor: tokens.accent.withValues(alpha: 0.55),
                    );
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            IconButton(
                              tooltip: '返回',
                              onPressed: widget.onBack,
                              icon: const Icon(
                                Icons.arrow_back_rounded,
                                color: Colors.white,
                                size: 26,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Android TV 代理订阅中心',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: compactHdr ? 17 : 22,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (!compactHdr) ...[
                              const SizedBox(width: 8),
                              statusPill,
                            ],
                          ],
                        ),
                        if (compactHdr) ...[
                          const SizedBox(height: 6),
                          statusPill,
                        ],
                      ],
                    );
                  },
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SingleCursorTabBar64(
                    key: const ValueKey('proxy-tv-tabs'),
                    style: CursorBarStyle64.capsule,
                    compact: true,
                    height: 36,
                    selectedIndex: _tab.index,
                    onSelect: (i) {
                      setState(() {
                        _tab = _ProxyTvTab64.values[i];
                        if (_tab == _ProxyTvTab64.nodes) {
                          _nodeFocus = 1;
                        }
                      });
                    },
                    items: const [
                      CursorTabItem64(id: 'overview', label: '连接总览'),
                      CursorTabItem64(id: 'nodes', label: '遥控选点'),
                      CursorTabItem64(id: 'routing', label: '分流规则'),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, bounds) {
                      final narrowTv = bounds.maxWidth < 680;
                      final railList = ListView(
                        shrinkWrap: narrowTv,
                        physics: narrowTv
                            ? const NeverScrollableScrollPhysics()
                            : null,
                        children: [
                          for (final (i, item) in _railItems.indexed) ...[
                            if (i > 0) const SizedBox(height: 10),
                            _tvCard(
                              context: context,
                              key: ValueKey('proxy-tv-rail-$i'),
                              focused: !_topTabFocused && _column == 0 && _railFocus == i,
                              active: _activeSubIdx == i,
                              tokens: tokens,
                              onTap: () {
                                setState(() {
                                  _column = 0;
                                  _railFocus = i;
                                  _activeSubIdx = i;
                                });
                                widget.onToast('TV 已选中 ${item.$1}');
                              },
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.$1,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    item.$2,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Color(0xFFAEB8C9),
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      );
                      final Widget rightPanel = _tab == _ProxyTvTab64.routing
                          ? ListView(
                              key: const ValueKey('proxy-tv-routing-panel'),
                              shrinkWrap: narrowTv,
                              physics: narrowTv
                                  ? const NeverScrollableScrollPhysics()
                                  : null,
                              children: [
                                for (final (i, rule) in _routingRules.indexed) ...[
                                  if (i > 0) const SizedBox(height: 10),
                                  _tvCard(
                                    context: context,
                                    key: ValueKey('proxy-tv-route-$i'),
                                    focused: !_topTabFocused && _column == 1 && _routingFocus == i,
                                    active: _enabledRoutes.contains(i),
                                    tokens: tokens,
                                    onTap: () {
                                      setState(() {
                                        _column = 1;
                                        _routingFocus = i;
                                        if (_enabledRoutes.contains(i)) {
                                          _enabledRoutes.remove(i);
                                        } else {
                                          _enabledRoutes.add(i);
                                        }
                                      });
                                      widget.onToast('TV 分流规则 · ${rule.$1}');
                                    },
                                    child: Row(
                                      children: [
                                        Icon(
                                          _enabledRoutes.contains(i)
                                              ? Icons.check_box_rounded
                                              : Icons.check_box_outline_blank_rounded,
                                          color: _enabledRoutes.contains(i)
                                              ? tokens.success
                                              : const Color(0xFFAEB8C9),
                                          size: 22,
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                rule.$1,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                rule.$2,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  color: Color(0xFFAEB8C9),
                                                  fontSize: 13,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        _pxPill(
                                          context,
                                          _enabledRoutes.contains(i) ? '已开启' : '直连',
                                          foreground: Colors.white,
                                          background: _enabledRoutes.contains(i)
                                              ? tokens.accent
                                              : const Color(0xFF283042),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            )
                          : ListView(
                              shrinkWrap: narrowTv,
                              physics: narrowTv
                                  ? const NeverScrollableScrollPhysics()
                                  : null,
                              children: [
                                if (_tab == _ProxyTvTab64.nodes) ...[
                                  DecoratedBox(
                                    key: const ValueKey('proxy-tv-nodes-banner'),
                                    decoration: ShapeDecoration(
                                      color: const Color(0xFF1A2945),
                                      shape: SurfaceScale64.squircle(
                                        12,
                                        side: BorderSide(
                                          color: tokens.accent.withValues(alpha: 0.55),
                                          width: 1.0,
                                        ),
                                      ),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 9,
                                      ),
                                      child: Wrap(
                                        spacing: 12,
                                        runSpacing: 4,
                                        children: [
                                          Text(
                                            '当前焦点：${_defaultProxyNodes64[_nodeFocus].name}',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          Text(
                                            '已连接：${activeNode.name} · 按确定键立即切换',
                                            style: const TextStyle(
                                              color: Color(0xFFAED5FF),
                                              fontSize: 13,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                ],
                                for (final (i, node)
                                    in _defaultProxyNodes64.take(4).indexed) ...[
                                  if (i > 0) const SizedBox(height: 10),
                                  _tvCard(
                                    context: context,
                                    key: ValueKey('proxy-tv-node-$i'),
                                    focused: !_topTabFocused && _column == 1 && _nodeFocus == i,
                                    active: _activeNodeIdx == i,
                                    tokens: tokens,
                                    onTap: () {
                                      setState(() {
                                        _column = 1;
                                        _nodeFocus = i;
                                        _activeNodeIdx = i;
                                      });
                                      widget.onToast('TV 已切换节点 ${node.name}');
                                    },
                                    child: Row(
                                      children: [
                                        Icon(
                                          _activeNodeIdx == i
                                              ? Icons.check_circle_rounded
                                              : Icons.public_rounded,
                                          color: _activeNodeIdx == i
                                              ? tokens.accent
                                              : const Color(0xFFAEB8C9),
                                          size: 22,
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                '${node.name} · ${node.regionLabel}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                '${node.protocol} · ${node.unlocks.join(' / ')}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  color: Color(0xFFAEB8C9),
                                                  fontSize: 13,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Column(
                                          crossAxisAlignment: CrossAxisAlignment.end,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              '${node.latencyMs} ms',
                                              style: TextStyle(
                                                color: tokens.success,
                                                fontSize: 15,
                                                fontWeight: FontWeight.w700,
                                                fontFeatures: const [
                                                  FontFeature.tabularFigures(),
                                                ],
                                              ),
                                            ),
                                            Text(
                                              '${node.mbps} Mbps',
                                              style: const TextStyle(
                                                color: Color(0xFFAEB8C9),
                                                fontSize: 12.5,
                                                fontFeatures: [
                                                  FontFeature.tabularFigures(),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            );
                      if (narrowTv) {
                        return SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              railList,
                              const SizedBox(height: 12),
                              rightPanel,
                            ],
                          ),
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: (bounds.maxWidth * 0.34).clamp(240.0, 360.0),
                            child: railList,
                          ),
                          const SizedBox(width: 20),
                          Expanded(child: rightPanel),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
                DecoratedBox(
                  decoration: ShapeDecoration(
                    color: const Color(0xFF141822),
                    shape: SurfaceScale64.squircle(
                      12,
                      side: const BorderSide(
                        color: Color(0xFF283042),
                        width: 0.9,
                      ),
                    ),
                  ),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    child: Wrap(
                      spacing: 16,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '确定键切换 / 左右切栏',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '零 Android VpnService 冲突 · 支持遥控器 D-Pad 焦点',
                          style: TextStyle(
                            color: Color(0xFFAEB8C9),
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }
}
