import 'package:material_ui/material_ui.dart';

import 'studio_theme.dart';

/// Phase 5 live parity sections (`ecosystem_35`, `portrait_discussion_coverage`,
/// and `blindspot_coverage`) read exclusively from `atlas.parity`.
class ParityPhase5Sections extends StatelessWidget {
  const ParityPhase5Sections({super.key, required this.state});
  final StudioDeskState state;

  static int _asInt(Object? v) => v is num ? v.toInt() : 0;

  static Map<String, dynamic> _asMap(Object? v) =>
      v is Map ? Map<String, dynamic>.from(v) : const <String, dynamic>{};

  static List<String> _asStringList(Object? v) => v is List
      ? [for (final item in v) item.toString()]
      : const <String>[];

  static List<Map<String, dynamic>> _asMapList(Object? v) => v is List
      ? [for (final item in v) if (item is Map) Map<String, dynamic>.from(item)]
      : const <Map<String, dynamic>>[];

  String _boardTitle(String id) {
    final entry = state.atlas.entries[id];
    return entry is Map ? (entry['title'] ?? id).toString() : id;
  }

  @override
  Widget build(BuildContext context) {
    final chrome = state.chrome;
    final raw = state.atlas.parity;
    final eco = _asMap(raw['ecosystem_35']);
    final disc = _asMap(raw['portrait_discussion_coverage']);
    final blind = _asMap(raw['blindspot_coverage']);
    final blueprint = _asMap(raw['blueprint_coverage']);
    if (eco.isEmpty && disc.isEmpty && blind.isEmpty && blueprint.isEmpty) {
      return const SizedBox.shrink();
    }

    final buckets = _asMap(eco['buckets']);
    final ecoTotal = _asInt(eco['total_platforms']);
    final ecoCatalog = _asInt(eco['catalog_site_entries']);
    final ecoProviders = _asInt(eco['provider_source_files']);
    final ecoIcons = _asInt(eco['icon_assets']);
    final missingIcons = _asStringList(eco['missing_icons']);
    final missingSites = _asStringList(eco['missing_site_entries']);
    final ecoAllMatched =
        ecoTotal > 0 &&
        ecoCatalog >= ecoTotal &&
        missingIcons.isEmpty &&
        missingSites.isEmpty;
    final ecoBoards = _asStringList(eco['boards']);
    final ecoDims = _asStringList(eco['dimensions']);

    final discBoards = _asStringList(disc['identities']);
    final discFlags = _asStringList(disc['flags']);
    final vpnSlotReady = disc['vpn_tool_slot'] == true;

    final blindAreas = _asMapList(blind['areas']);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (eco.isNotEmpty) ...[
          const SizedBox(height: 14),
          _sectionCard(
            chrome,
            key: const ValueKey('parity-section-ecosystem35'),
            title: 'E. 35 平台生态对账（ecosystem_35）',
            trailing: _pill(
              chrome,
              text: ecoAllMatched
                  ? '$ecoCatalog/$ecoTotal 平台画布与图标齐备 · Provider 文件 $ecoProviders（空根待建）'
                  : '$ecoCatalog/$ecoTotal 平台存在缺漏 (缺图标 ${missingIcons.length} / 缺目录 ${missingSites.length})',
              tone: ecoAllMatched ? chrome.statusWired : chrome.statusRefactor,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _pill(
                      chrome,
                      text: '国内直连 ${_asInt(buckets['domestic'])}',
                      tone: chrome.statusWired,
                    ),
                    _pill(
                      chrome,
                      text: '海外代理 ${_asInt(buckets['overseas'])}',
                      tone: chrome.statusReady,
                    ),
                    _pill(
                      chrome,
                      text: 'IPTV ${_asInt(buckets['iptv'])}',
                      tone: chrome.accent,
                    ),
                    _pill(
                      chrome,
                      text: '图标 $ecoIcons/$ecoTotal · 缺漏 ${_asStringList(eco['missing_icons']).length}',
                      tone: chrome.inkMuted,
                    ),
                    _pill(
                      chrome,
                      text: '${_asInt(eco['board_count'])} 画布 · ${_asInt(eco['stage_count'])} 阶段',
                      tone: chrome.inkMuted,
                    ),
                  ],
                ),
                if (ecoDims.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 5,
                    children: [
                      for (final d in ecoDims)
                        _pill(chrome, text: d, tone: chrome.inkSubtle),
                    ],
                  ),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final b in ecoBoards)
                      _jumpButton(
                        chrome,
                        key: ValueKey('parity-eco-$b'),
                        label: '${_boardTitle(b)} ($b)',
                        onTap: () => state.selectBoardById(b),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
        if (disc.isNotEmpty) ...[
          const SizedBox(height: 14),
          _sectionCard(
            chrome,
            key: const ValueKey('parity-section-room64'),
            title: 'F. 共享 room64 直播间与竖屏弹幕能力（portrait_discussion）',
            trailing: _pill(
              chrome,
              text: vpnSlotReady
                  ? "RoomPlan.allowed['vpn'] 已接入"
                  : "RoomPlan.allowed['vpn'] 待接入",
              tone: vpnSlotReady ? chrome.statusWired : chrome.statusRefactor,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _pill(
                      chrome,
                      text: '${_asInt(disc['board_count'])} 画布 · ${_asInt(disc['stage_count'])} 阶段',
                      tone: chrome.accent,
                    ),
                    for (final flag in discFlags)
                      _pill(
                        chrome,
                        text: 'RoomPlan.$flag',
                        tone: chrome.statusReady,
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final b in discBoards)
                      _jumpButton(
                        chrome,
                        key: ValueKey('parity-room64-$b'),
                        label: '${_boardTitle(b)} ($b)',
                        onTap: () => state.selectBoardById(b),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
        if (blind.isNotEmpty) ...[
          const SizedBox(height: 14),
          _sectionCard(
            chrome,
            key: const ValueKey('parity-section-blindspots'),
            title: 'G. 4 大生产韧性边界（blindspot_coverage）',
            trailing: _pill(
              chrome,
              text: '${blindAreas.length} 专题 · ${_asInt(blind['board_count'])} 画布 · ${_asInt(blind['stage_count'])} 阶段',
              tone: chrome.accent,
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final area in blindAreas)
                  _blindspotCard(chrome, area),
              ],
            ),
          ),
        ],
        if (blueprint.isNotEmpty) ...[
          const SizedBox(height: 14),
          _sectionCard(
            chrome,
            key: const ValueKey('parity-section-blueprint64'),
            title: 'H. 6.4 总蓝图合规门禁、运行时与主线 6.1.1 同步（Pack 9–11）',
            trailing: _pill(
              chrome,
              text: '${_asStringList(blueprint['identities']).length} 界面 · ${_asInt(blueprint['board_count'])} 画布 · ${_asInt(blueprint['stage_count'])} 阶段',
              tone: chrome.statusWired,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _pill(
                      chrome,
                      text: 'Pack 9 合规与门禁 · ${_asStringList(blueprint['compliance_identities']).length} 项',
                      tone: chrome.accent,
                    ),
                    _pill(
                      chrome,
                      text: 'Pack 10 运行时韧性 · ${_asStringList(blueprint['runtime_identities']).length} 项',
                      tone: chrome.statusReady,
                    ),
                    if (_asStringList(blueprint['mainline_identities']).isNotEmpty)
                      _pill(
                        chrome,
                        text: 'Pack 11 主线 6.1.1 · ${_asStringList(blueprint['mainline_identities']).length} 项',
                        tone: chrome.statusWired,
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final b in _asStringList(blueprint['identities']))
                      _jumpButton(
                        chrome,
                        key: ValueKey('parity-bp64-$b'),
                        label: '${_boardTitle(b)} ($b)',
                        onTap: () => state.selectBoardById(b),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _blindspotCard(StudioChromeColors chrome, Map<String, dynamic> area) {
    final id = (area['identity'] ?? '').toString();
    final summary = (area['summary'] ?? '').toString();
    final stages = _asStringList(area['stages']);
    final boards = _asInt(area['boards']);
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
                  _boardTitle(id),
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
              _pill(chrome, text: '$boards 图', tone: chrome.accent),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            summary,
            style: TextStyle(fontSize: 11, height: 1.35, color: chrome.inkMuted),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final s in stages)
                _pill(chrome, text: s, tone: chrome.inkSubtle),
            ],
          ),
          const SizedBox(height: 8),
          _jumpButton(
            chrome,
            key: ValueKey('parity-blindspot-$id'),
            label: id,
            onTap: () => state.selectBoardById(id),
          ),
        ],
      ),
    );
  }

  Widget _sectionCard(
    StudioChromeColors chrome, {
    Key? key,
    required String title,
    Widget? trailing,
    required Widget child,
  }) {
    return Container(
      key: key,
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
