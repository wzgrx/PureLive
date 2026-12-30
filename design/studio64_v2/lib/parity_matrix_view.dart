import 'package:material_ui/material_ui.dart';

import 'parity_phase5_sections.dart';
import 'studio_theme.dart';

/// Multi-Client, All-History (#1–#365), and Mainline Feature Parity Dashboard.
/// Reads live metrics exclusively from `atlas.parity` (`assets/parity_manifest.json`).
class ParityMatrixView extends StatelessWidget {
  const ParityMatrixView({super.key, required this.state});
  final StudioDeskState state;

  static int _asInt(Object? v) => v is num ? v.toInt() : 0;

  static List<String> _asStringList(Object? v) => v is List
      ? [for (final item in v) item.toString()]
      : const <String>[];

  static Map<String, dynamic> _asMap(Object? v) =>
      v is Map ? Map<String, dynamic>.from(v) : const <String, dynamic>{};

  static (String label, Color tone) _platformBadge(
    String name,
    String status,
    StudioChromeColors chrome,
  ) {
    if (name == 'Windows' && status.contains('退出 0')) {
      return ('已真跑', chrome.statusWired);
    }
    if (status.contains('已构建并签名')) {
      return ('已构建', chrome.statusReady);
    }
    if (status.contains('CI 编译')) {
      return ('CI 仅编', chrome.statusRefactor);
    }
    return ('待真机', chrome.inkMuted);
  }

  static List<(String id, String? profile, String? stage, String label)> _platformJumps(
    Map<String, dynamic> platform,
  ) {
    final name = (platform['name'] ?? '').toString();
    final ev = _asMap(platform['evidence']);
    final explicit = _asStringList(ev['boards']);
    return switch (name) {
      'Android Phone' => const [
        ('route.Favorite', 'android', null, '关注首页'),
        ('mini.translated_window', 'android', null, '小窗翻译'),
        ('proxy.hub', 'android', null, '代理总控'),
      ],
      'Android Tablet/Fold' => const [
        ('client.fold_ios_safe', 'fold', null, '折叠屏避让'),
        ('route.Favorite', 'pad', null, '平板关注'),
      ],
      'Android TV / Fire TV' => [
        for (final id in explicit) (id, 'tv', null, id.replaceFirst('tv.', '')),
        ('proxy.tv', 'tv', null, '电视代理'),
      ],
      'iOS' => const [
        ('client.fold_ios_safe', 'ios', null, 'iPhone 安全区'),
        ('route.Favorite', 'ios', null, 'iOS 关注'),
      ],
      'iPadOS' => const [
        ('route.Favorite', 'ipad', null, 'iPad 关注'),
        ('translation.multiview_cc', 'ipad', null, '多画面翻译'),
      ],
      'Windows' => const [
        ('client.desktop_tray', 'windows', null, '桌面托盘'),
        ('route.LivePlay', 'windows', null, '桌面直播间'),
      ],
      'macOS' => const [
        ('client.macos_window', 'mac', null, '#364 macOS 窗口'),
        ('route.Favorite', 'mac', null, 'macOS 关注'),
      ],
      'Linux' => const [
        ('client.desktop_tray', 'linux', 'wayland', '#283 Wayland 托盘'),
        ('route.Favorite', 'linux', null, 'Linux 关注'),
      ],
      _ => [for (final id in explicit) (id, null, null, id)],
    };
  }

  @override
  Widget build(BuildContext context) {
    final chrome = state.chrome;
    final manifest = state.atlas.parityManifest;
    if (manifest.isEmpty) {
      return Center(
        child: Text(
          '未检测到 assets/parity_manifest.json，请运行 python -X utf8 parity_scan.py 生成。',
          style: TextStyle(fontSize: 13, color: chrome.inkMuted),
        ),
      );
    }

    final counts = manifest.counts;
    final metrics = manifest.metrics;
    final census = manifest.githubCensus;
    final toolchain = manifest.androidToolchain;
    final widgetRefs = _asMap(counts['widget_refs']);

    final baseBoards = _asInt(counts['base_boards']);
    final extBoards = _asInt(counts['extension_boards']);
    final totalBoards = _asInt(counts['total_boards']);
    final renderedFrames = _asInt(counts['rendered_frames']);

    final issuesTotal = _asInt(census['issues_total']);
    final issuesOpen = _asInt(census['issues_open']);
    final issuesClosed = _asInt(census['issues_closed']);
    final prsTotal = _asInt(census['prs_total']);
    final prsMerged = _asInt(census['prs_merged']);
    final prsClosedUnmerged = _asInt(census['prs_closed_unmerged']);
    final feedbackRows = _asInt(census['feedback_csv_rows']);
    final feedbackUnverified = _asInt(census['feedback_csv_unverified']);
    final unverifiedTopics = _asMap(census['unverified_topics']).entries.toList()
      ..sort((a, b) => _asInt(b.value).compareTo(_asInt(a.value)));
    final unverifiedRatio = feedbackRows > 0
        ? (feedbackUnverified / feedbackRows).clamp(0.0, 1.0)
        : 0.0;

    return ColoredBox(
      key: const ValueKey('parity-matrix-view'),
      color: chrome.canvasBg,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1040),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _sectionCard(
                    chrome,
                    title: 'A. 仓库真实现状与 U / V / D / M / E / R 对账卡',
                    trailing: Text(
                      'v${manifest.clientVersion} · 主线 ${census['master_release'] ?? 'v6.1.1+6102'} · SDK ${toolchain['compileSdk'] ?? '37.2'} · JVM ${toolchain['jvmTarget'] ?? '21'} · Media3 ${toolchain['media3'] ?? '1.11.2'} · WebRTC ${toolchain['webrtcSdk'] ?? '150.7871.10'}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: chrome.accent,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            _metricTile(
                              chrome,
                              code: 'U',
                              label: 'Studio UI',
                              value: '$totalBoards 画布',
                              detail:
                                  '$baseBoards 基准 + $extBoards 6.4+ 扩展 · ${_asInt(counts['total_identities'])} 界面',
                            ),
                            _metricTile(
                              chrome,
                              code: 'V',
                              label: '渲染覆盖',
                              value: '$renderedFrames / $totalBoards',
                              detail:
                                  '基准 ${_asInt(_asMap(metrics['V'])['rendered_base'])} · 扩展 ${_asInt(_asMap(metrics['V'])['rendered_extensions'])}',
                            ),
                            _metricTile(
                              chrome,
                              code: 'D',
                              label: 'Design OS 6.4',
                              value: '${_asInt(counts['astra_ui_design64_files'])} 文件',
                              detail:
                                  'layout64 ${_asInt(counts['astra_ui_layout64_files'])} · Shader ${_asInt(counts['shaders'])}',
                            ),
                            _metricTile(
                              chrome,
                              code: 'M',
                              label: '共享生产模块',
                              value: '${_asInt(counts['astra_ui_prod_files'])} 文件',
                              detail:
                                  'studio64 ${_asInt(counts['astra_ui_studio64_files'])} · ext_* ${_asInt(counts['astra_ui_extension_files'])} · room64 ${_asInt(counts['astra_ui_room64_files'])}',
                            ),
                            _metricTile(
                              chrome,
                              code: 'E',
                              label: '6.4+ 扩展包',
                              value: '${_asInt(_asMap(metrics['E'])['packs'])} 包 / $extBoards 图',
                              detail:
                                  '${_asInt(counts['extension_identities'])} 个独立扩展身份',
                            ),
                            _metricTile(
                              chrome,
                              code: 'R',
                              label: '客户端业务接入',
                              value: '${_asInt(counts['astra_ui_imports'])} 处导入',
                              detail:
                                  'presentation ${_asInt(counts['presentation_files'])} · client ${_asInt(counts['client_files'])}',
                            ),
                          ],
                        ),
                        if (widgetRefs.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final entry in widgetRefs.entries)
                                _pill(
                                  chrome,
                                  text: '${entry.key}: ${_asInt(entry.value)}',
                                  tone: _asInt(entry.value) > 0
                                      ? chrome.statusWired
                                      : chrome.inkSubtle,
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  _sectionCard(
                    chrome,
                    title: 'B. ${manifest.platforms.length} 端多客户端覆盖与真实交付台账',
                    trailing: Text(
                      '${manifest.platforms.length} 端全盘核验 · 诚实区分真跑 / 构建 / CI / 未实测',
                      style: TextStyle(fontSize: 11, color: chrome.inkMuted),
                    ),
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final p in manifest.platforms)
                          _platformCard(chrome, p),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  _sectionCard(
                    chrome,
                    title:
                        'C. 全历史 ${census['range'] ?? '#1–#365'} 台账 · ${manifest.historicalClusters.length} 大高频聚类 · ${manifest.issues.length} 项核心追踪 Issue',
                    trailing: Text(
                      '${census['range'] ?? '#1..#365'} 全量统计',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: chrome.accent,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            _kpiBox(
                              chrome,
                              title: 'GitHub Issues',
                              value: '$issuesTotal',
                              sub: '$issuesOpen 开放 · $issuesClosed 已关闭',
                              color: chrome.accent,
                            ),
                            _kpiBox(
                              chrome,
                              title: 'Pull Requests',
                              value: '$prsTotal',
                              sub: '$prsMerged 已合入 · $prsClosedUnmerged 未合入关闭',
                              color: chrome.statusWired,
                            ),
                            _kpiBox(
                              chrome,
                              title: 'feedback.csv 真机待验缺口',
                              value: '$feedbackUnverified / $feedbackRows',
                              sub:
                                  '${(unverifiedRatio * 100).toStringAsFixed(1)}% 仍标待验/缺真机证据',
                              color: chrome.statusRefactor,
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            height: 6,
                            color: chrome.panelElevated,
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: unverifiedRatio,
                              child: Container(color: chrome.statusRefactor),
                            ),
                          ),
                        ),
                        if (unverifiedTopics.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(
                            'Top 待真机复核主题（governance/feedback.csv）',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: chrome.inkMuted,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final entry in unverifiedTopics.take(10))
                                _pill(
                                  chrome,
                                  text: '${entry.key} · ${_asInt(entry.value)}',
                                  tone: chrome.statusRefactor,
                                ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 14),
                        Text(
                          '${manifest.historicalClusters.length} 大高频返工聚类（点击画布徽章直达 Studio 实时交互）',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: chrome.ink,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            for (final cluster in manifest.historicalClusters)
                              _clusterCard(chrome, cluster),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Text(
                          '核心 ${manifest.issues.length} 项 Issue（#361–#365 · ${issuesOpen == 0 ? "origin/master 已全部关闭" : "$issuesOpen 项开放"}）对账',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: chrome.ink,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            for (final issue in manifest.issues)
                              _issueCard(chrome, issue),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  _sectionCard(
                    chrome,
                    title:
                        'D. 主线 origin/master ${manifest.mainlineFeatures.length} 大核心模块对账卡',
                    trailing: Text(
                      'Studio 6.4 设计与交互已落地 · 客户端业务层待合流',
                      style: TextStyle(fontSize: 11, color: chrome.inkMuted),
                    ),
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final feat in manifest.mainlineFeatures)
                          _featureCard(chrome, feat),
                      ],
                    ),
                  ),
                  ParityPhase5Sections(state: state),
                  if (manifest.statusSource.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      manifest.statusSource,
                      style: TextStyle(fontSize: 11, color: chrome.inkSubtle),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionCard(
    StudioChromeColors chrome, {
    required String title,
    Widget? trailing,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: chrome.panel,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: chrome.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: chrome.ink,
                ),
              ),
              if (trailing != null) trailing,
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _metricTile(
    StudioChromeColors chrome, {
    required String code,
    required String label,
    required String value,
    required String detail,
  }) {
    return Container(
      width: 242,
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: chrome.panelElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: chrome.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 20,
                height: 20,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: chrome.accentSoft,
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  code,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: chrome.accent,
                  ),
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: chrome.inkMuted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: chrome.ink,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 3),
          Text(
            detail,
            style: TextStyle(
              fontSize: 10.5,
              color: chrome.inkSubtle,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  Widget _kpiBox(
    StudioChromeColors chrome, {
    required String title,
    required String value,
    required String sub,
    required Color color,
  }) {
    return Container(
      width: 290,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: chrome.panelElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: chrome.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(fontSize: 11.5, color: chrome.inkMuted)),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(sub, style: TextStyle(fontSize: 11, color: chrome.inkSubtle)),
        ],
      ),
    );
  }

  Widget _platformCard(StudioChromeColors chrome, Map<String, dynamic> p) {
    final name = (p['name'] ?? '').toString();
    final status = (p['status'] ?? '').toString();
    final (badge, tone) = _platformBadge(name, status, chrome);
    final jumps = _platformJumps(p);
    return Container(
      width: 242,
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: chrome.panelElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: chrome.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: chrome.ink,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              _pill(chrome, text: badge, tone: tone),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            status,
            style: TextStyle(fontSize: 11, height: 1.35, color: chrome.inkMuted),
          ),
          if (jumps.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                for (final j in jumps)
                  _jumpButton(
                    chrome,
                    key: ValueKey('parity-platform-$name-${j.$1}'),
                    label: j.$4,
                    onTap: () => state.selectBoardById(
                      j.$1,
                      preferredProfile: j.$2,
                      preferredStage: j.$3,
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _clusterCard(StudioChromeColors chrome, Map<String, dynamic> cluster) {
    final id = (cluster['id'] ?? '').toString();
    final title = (cluster['title'] ?? id).toString();
    final range = (cluster['range'] ?? '').toString();
    final issues = _asInt(cluster['issues']);
    final prs = _asInt(cluster['prs']);
    final summary = (cluster['summary'] ?? '').toString();
    final boards = _asStringList(cluster['boards']);

    return Container(
      width: 318,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: chrome.panelElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: chrome.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: chrome.ink,
                  ),
                ),
              ),
              Text(
                range,
                style: TextStyle(
                  fontSize: 10.5,
                  letterSpacing: 0.2,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: chrome.accent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '$issues Issue · $prs PR',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: chrome.statusRefactor,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            summary,
            style: TextStyle(fontSize: 11, height: 1.35, color: chrome.inkMuted),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final b in boards)
                _jumpButton(
                  chrome,
                  key: ValueKey('parity-cluster-$id-$b'),
                  label: _boardTitle(b),
                  onTap: () => state.selectBoardById(b),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _issueCard(StudioChromeColors chrome, Map<String, dynamic> issue) {
    final id = (issue['id'] ?? '').toString();
    final title = (issue['title'] ?? '').toString();
    final studioStatus = (issue['studio_status'] ?? '').toString();
    final clientStatus = (issue['client_status'] ?? '').toString();
    final boards = _asStringList(issue['boards']);
    return Container(
      width: 318,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: chrome.panelElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: chrome.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _pill(chrome, text: id, tone: chrome.accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: chrome.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '$studioStatus · $clientStatus',
            style: TextStyle(fontSize: 11, color: chrome.inkMuted),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final b in boards)
                _jumpButton(
                  chrome,
                  key: ValueKey('parity-issue-$id-$b'),
                  label: _boardTitle(b),
                  onTap: () => state.selectBoardById(b),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _featureCard(StudioChromeColors chrome, Map<String, dynamic> feat) {
    final id = (feat['id'] ?? '').toString();
    final source = (feat['source'] ?? '').toString();
    final summary = (feat['summary'] ?? '').toString();
    final studioStatus = (feat['studio_status'] ?? '').toString();
    final clientStatus = (feat['client_status'] ?? '').toString();
    final boards = _asStringList(feat['boards']);
    final rawTitle = (feat['title'] ?? '').toString().trim();
    final title = rawTitle.isNotEmpty
        ? '$id · $rawTitle'
        : id == 'live_proxy'
        ? 'live_proxy · 内置 sing-box VPN 代理'
        : id == 'live_translate_v2'
        ? 'live_translate v2 · 四区翻译与端侧引擎'
        : id == 'mainline_v611'
        ? 'mainline_v611 · 主线 v6.1.1 顶固预览 · Companion · 小窗翻译'
        : id;

    return Container(
      width: 484,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: chrome.panelElevated,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: chrome.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: chrome.ink,
                  ),
                ),
              ),
              _pill(chrome, text: source, tone: chrome.statusReady),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            summary,
            style: TextStyle(fontSize: 11.5, height: 1.4, color: chrome.inkMuted),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              _pill(chrome, text: studioStatus, tone: chrome.statusWired),
              _pill(chrome, text: clientStatus, tone: chrome.statusRefactor),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final b in boards)
                _jumpButton(
                  chrome,
                  key: ValueKey('parity-feature-$id-$b'),
                  label: '${_boardTitle(b)} ($b)',
                  onTap: () => state.selectBoardById(b),
                ),
            ],
          ),
        ],
      ),
    );
  }

  String _boardTitle(String id) {
    final entry = state.atlas.entries[id];
    return entry is Map ? (entry['title'] ?? id).toString() : id;
  }

  Widget _pill(
    StudioChromeColors chrome, {
    required String text,
    required Color tone,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: tone.withValues(alpha: 0.35)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: tone,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }

  Widget _jumpButton(
    StudioChromeColors chrome, {
    Key? key,
    required String label,
    required VoidCallback onTap,
  }) {
    return Material(
      key: key,
      color: chrome.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(7),
        side: BorderSide(color: chrome.accent.withValues(alpha: 0.45)),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.open_in_new_rounded, size: 11.5, color: chrome.accent),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: chrome.accent,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
