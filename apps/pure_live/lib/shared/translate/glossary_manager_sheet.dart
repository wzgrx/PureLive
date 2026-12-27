import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_models.dart';

/// Opens the Sheet 05 scoped Glossary manager (`当前房间 > 主播级 > 全局`).
Future<void> showGlossaryManagerSheet(BuildContext context, TranslationHost host) => showLiveFluidSheet<void>(
  context,
  title: '分房间术语表',
  scrollableBody: false,
  forcedDark: Theme.of(context).brightness == Brightness.dark,
  body: (_) => GlossaryManagerSheet(host: host),
);

/// Full Sheet 05 Glossary manager with 3 scope tabs, language-pair filter,
/// search, add/delete, and batch JSON import/export with conflict resolution.
class GlossaryManagerSheet extends StatefulWidget {
  /// Creates the glossary manager sheet.
  const new({required this.host, super.key});

  /// Active translation host.
  final TranslationHost host;

  @override
  State<GlossaryManagerSheet> createState() => _GlossaryManagerSheetState();
}

class _GlossaryManagerSheetState extends State<GlossaryManagerSheet> {
  GlossaryScope _scope = GlossaryScope.global;
  String _langFilter = 'all';
  String _query = '';
  final _srcCtrl = TextEditingController();
  final _dstCtrl = TextEditingController();

  @override
  void dispose() {
    _srcCtrl.dispose();
    _dstCtrl.dispose();
    super.dispose();
  }

  static const _langOptions = [('all', '全部语对'), ('ja', '日 → 中'), ('en', '英 → 中'), ('ko', '韩 → 中')];

  String _scopeLabel(GlossaryScope s) => switch (s) {
    GlossaryScope.room => '当前房间',
    GlossaryScope.streamer => '主播级',
    GlossaryScope.global => '全局',
  };

  Future<void> _addEntry() async {
    final src = _srcCtrl.text.trim();
    final dst = _dstCtrl.text.trim();
    if (src.isEmpty || dst.isEmpty) {
      AppNavigator.toast('请填写原文词条与目标译文');
      return;
    }
    final prefs = widget.host.preferences;
    final srcLang = _langFilter == 'all' ? (prefs.sourceLanguage == 'auto' ? 'en' : prefs.sourceLanguage) : _langFilter;
    final entry = GlossaryEntry(
      id: 'g-${DateTime.now().microsecondsSinceEpoch}',
      sourceTerm: src,
      targetTerm: dst,
      sourceLanguage: srcLang,
      targetLanguage: prefs.targetLanguage,
      scope: _scope,
      roomKey: _scope == GlossaryScope.room ? widget.host.activeRoomKey : '',
      streamerKey: _scope == GlossaryScope.streamer ? widget.host.activeRoomKey : '',
    );
    await widget.host.updatePreferences(
      prefs.copyWith(glossary: [...prefs.glossary, entry], glossaryRevision: prefs.glossaryRevision + 1),
    );
    _srcCtrl.clear();
    _dstCtrl.clear();
    AppNavigator.toast('已添加术语：$src -> $dst');
  }

  Future<void> _deleteEntry(GlossaryEntry target) async {
    final prefs = widget.host.preferences;
    final next = prefs.glossary.where((e) => e.id != target.id).toList();
    await widget.host.updatePreferences(prefs.copyWith(glossary: next, glossaryRevision: prefs.glossaryRevision + 1));
  }

  Future<void> _exportJson() async {
    final entries = widget.host.preferences.glossary;
    final payload = const JsonEncoder.withIndent('  ').convert([for (final e in entries) e.toJson()]);
    await Clipboard.setData(ClipboardData(text: payload));
    AppNavigator.toast('已导出 ${entries.length} 条术语 JSON 到剪贴板');
  }

  Future<void> _showBatchImportDialog() async {
    final ctrl = TextEditingController();
    var conflict = 'keep';
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    final rawClip = clip?.text?.trim() ?? '';
    if (rawClip.startsWith('[') || rawClip.startsWith('{')) ctrl.text = rawClip;
    if (!mounted) {
      ctrl.dispose();
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('批量导入术语表 JSON'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: ctrl,
                    minLines: 4,
                    maxLines: 8,
                    decoration: const InputDecoration(
                      labelText: 'JSON 数组（含 sourceTerm / targetTerm）',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  LiveSlidingSegmentBar<String>(
                    selected: conflict,
                    options: const [
                      LiveSegmentOption(value: 'keep', label: '保留现有'),
                      LiveSegmentOption(value: 'overwrite', label: '覆盖'),
                      LiveSegmentOption(value: 'skip', label: '跳过冲突'),
                    ],
                    onChanged: (v) => setLocal(() => conflict = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('取消')),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('导入')),
          ],
        ),
      ),
    );
    final rawText = ctrl.text.trim();
    ctrl.dispose();
    if (confirmed != true || rawText.isEmpty) return;
    try {
      final decoded = jsonDecode(rawText);
      final list = decoded is List
          ? decoded
          : (decoded is Map && decoded['entries'] is List ? decoded['entries'] as List : const <Object?>[]);
      final prefs = widget.host.preferences;
      final existing = List<GlossaryEntry>.of(prefs.glossary);
      var added = 0;
      for (final item in list) {
        if (item is! Map) continue;
        final src = (item['sourceTerm'] ?? item['source'] ?? '').toString().trim();
        final dst = (item['targetTerm'] ?? item['target'] ?? '').toString().trim();
        if (src.isEmpty || dst.isEmpty) continue;
        final dupIdx = existing.indexWhere((e) => e.sourceTerm.toLowerCase() == src.toLowerCase());
        final entry = GlossaryEntry(
          id: 'imp-${DateTime.now().microsecondsSinceEpoch}-$added',
          sourceTerm: src,
          targetTerm: dst,
          sourceLanguage: (item['sourceLanguage'] ?? 'en').toString(),
          targetLanguage: (item['targetLanguage'] ?? prefs.targetLanguage).toString(),
          scope: _scope,
          roomKey: _scope == GlossaryScope.room ? widget.host.activeRoomKey : '',
          streamerKey: _scope == GlossaryScope.streamer ? widget.host.activeRoomKey : '',
        );
        if (dupIdx >= 0) {
          if (conflict == 'overwrite') {
            existing[dupIdx] = entry;
            added++;
          }
        } else {
          existing.add(entry);
          added++;
        }
      }
      await widget.host.updatePreferences(
        prefs.copyWith(glossary: existing, glossaryRevision: prefs.glossaryRevision + 1),
      );
      AppNavigator.toast('术语表导入完成（变更 $added 条）');
    } on Object catch (e) {
      AppNavigator.toast('JSON 格式无效：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = StudioTranslatePalette.of(context);
    return ListenableBuilder(
      listenable: widget.host,
      builder: (context, _) {
        final all = widget.host.preferences.glossary;
        final q = _query.trim().toLowerCase();
        final filtered = all.where((e) {
          if (e.scope != _scope) return false;
          if (_langFilter != 'all' && !e.sourceLanguage.toLowerCase().startsWith(_langFilter)) return false;
          if (q.isNotEmpty && !e.sourceTerm.toLowerCase().contains(q) && !e.targetTerm.toLowerCase().contains(q)) {
            return false;
          }
          return true;
        }).toList();
        return Column(
          key: const ValueKey('glossary-manager-sheet'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '生效优先级：当前房间 > 主播级 > 全局 · 修改后仅对新句生效',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: pal.sub),
                  ),
                  const SizedBox(height: 8),
                  LiveSlidingSegmentBar<GlossaryScope>(
                    selected: _scope,
                    options: [
                      LiveSegmentOption(
                        value: GlossaryScope.room,
                        label: '当前房间 (${all.where((e) => e.scope == GlossaryScope.room).length})',
                      ),
                      LiveSegmentOption(
                        value: GlossaryScope.streamer,
                        label: '主播级 (${all.where((e) => e.scope == GlossaryScope.streamer).length})',
                      ),
                      LiveSegmentOption(
                        value: GlossaryScope.global,
                        label: '全局 (${all.where((e) => e.scope == GlossaryScope.global).length})',
                      ),
                    ],
                    onChanged: (s) => setState(() => _scope = s),
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final (code, label) in _langOptions) ...[
                          ChoiceChip(
                            label: Text(label),
                            selected: _langFilter == code,
                            onSelected: (_) => setState(() => _langFilter = code),
                          ),
                          const SizedBox(width: 6),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: '搜索原文或译文词条…',
                      prefixIcon: Icon(AppIcons.search, size: 18),
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _srcCtrl,
                          decoration: const InputDecoration(isDense: true, hintText: '原文（如 草 / Pog）'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _dstCtrl,
                          decoration: const InputDecoration(isDense: true, hintText: '译文（如 哈哈 / 太秀了）'),
                        ),
                      ),
                      const SizedBox(width: 6),
                      FilledButton(onPressed: () => unawaited(_addEntry()), child: const Text('新增')),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Text(
                        '${_scopeLabel(_scope)}暂无匹配术语',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: pal.sub),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => Divider(height: 1, color: pal.line.withValues(alpha: 0.5)),
                      itemBuilder: (_, i) {
                        final item = filtered[i];
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text('${item.sourceTerm}  ->  ${item.targetTerm}'),
                          subtitle: Text(
                            '${item.sourceLanguage} -> ${item.targetLanguage} · ${_scopeLabel(item.scope)}',
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: pal.sub),
                          ),
                          trailing: IconButton(
                            tooltip: '删除术语',
                            icon: const Icon(AppIcons.delete, size: 18),
                            onPressed: () => unawaited(_deleteEntry(item)),
                          ),
                        );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => unawaited(_showBatchImportDialog()),
                      child: const Text('批量导入 JSON'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.tonal(
                      onPressed: all.isEmpty ? null : () => unawaited(_exportJson()),
                      child: const Text('导出术语表'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
