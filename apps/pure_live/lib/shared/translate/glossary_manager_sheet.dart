import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/panels/room_panel.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_models.dart';

/// Opens the Sheet 05 scoped Glossary & Built-In Slang manager (`当前房间 > 主播级 > 全局`)
/// inside PureLive's unified [RoomPanelScope] when inside a live room.
Future<void> showGlossaryManagerSheet(BuildContext context, [TranslationHost? host]) {
  final panels = RoomPanelScope.maybeOf(context);
  if (panels != null) {
    panels.open(RoomPanelKind.glossary);
    return Future<void>.value();
  }
  return showRoomPanelSheet(
    context,
    heightFactor: 0.76,
    builder: (sheetContext, close) => RoomGlossaryPanel(
      host: host,
      onClose: close,
      dragToClose: MediaQuery.sizeOf(sheetContext).width < sidePanelBreakpoint,
    ),
  );
}

/// Unified [RoomSidePanel] wrapper for [GlossaryManagerSheet].
class RoomGlossaryPanel extends ConsumerWidget {
  /// Creates the unified room glossary panel.
  const new({required this.onClose, this.host, this.onBack, this.dragToClose = false, super.key});

  /// Optional explicit translation host (resolved from Riverpod when null).
  final TranslationHost? host;

  /// Closes the panel.
  final VoidCallback onClose;

  /// Optional back callback returning to the translation control panel.
  final VoidCallback? onBack;

  /// A downward drag on the header closes the panel (portrait).
  final bool dragToClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final resolvedHost = host ?? ref.watch<TranslationHost>(translationHostProvider);
    return RoomSidePanel(
      key: const ValueKey('live-play-glossary-panel'),
      title: '术语表与黑话词库',
      leading: onBack == null ? null : IconButton(tooltip: '返回', icon: const Icon(AppIcons.back), onPressed: onBack),
      onClose: onClose,
      dragToClose: dragToClose,
      child: GlossaryManagerSheet(host: resolvedHost),
    );
  }
}

enum _GlossarySection { custom, builtIn, tester }

/// Enhanced Glossary & Built-In Slang Manager featuring:
/// - Scoped custom glossary (`当前房间 > 主播级 > 全局`), inline editing & case sensitivity
/// - 6 categorized built-in streaming/FPS/MOBA/VTuber/LCK/RTA slang conversion packs (260+ entries)
/// - 1-tap override of any built-in term into the user's custom glossary
/// - Real-time match & translation preview sandbox
/// - Multi-format batch import/export (JSON, `原文=译文`, `原文 -> 译文`, TSV, CSV)
class GlossaryManagerSheet extends StatefulWidget {
  /// Creates the glossary manager sheet.
  const new({required this.host, super.key});

  /// Active translation host.
  final TranslationHost host;

  @override
  State<GlossaryManagerSheet> createState() => _GlossaryManagerSheetState();
}

class _GlossaryManagerSheetState extends State<GlossaryManagerSheet> {
  _GlossarySection _section = _GlossarySection.custom;
  GlossaryScope _scope = GlossaryScope.global;
  String _langFilter = 'all';
  String _query = '';
  bool _newCaseSensitive = false;
  GlossaryMatchMode _newMatchMode = GlossaryMatchMode.word;

  SlangPackCategory? _builtInCatFilter;
  String _builtInQuery = '';

  final _srcCtrl = TextEditingController();
  final _dstCtrl = TextEditingController();
  final _testCtrl = TextEditingController(text: 'Yo bro, pull up your stream! Solo player raiding on stream.');
  bool _testingLive = false;
  String? _liveTestResult;
  String? _liveTestMeta;

  @override
  void dispose() {
    _srcCtrl.dispose();
    _dstCtrl.dispose();
    _testCtrl.dispose();
    super.dispose();
  }

  static const _langOptions = [('all', '全部语对'), ('en', '英 → 中'), ('ja', '日 → 中'), ('ko', '韩 → 中')];

  static const _samplePhrases = [
    'Yo bro, pull up your stream! Solo player raiding on stream.',
    'He whiffed the one tap and got third party clapped, no cap.',
    '💀💀💀 @Caedrel xdd caedStare o7',
    'Everyone gets autofilled off-role and feeding, literal hivemind!',
    'てぇてぇ 神回 切り抜き 助かる',
    '폼 미쳤다 레전드 캐리 ㅋㅋㅋ',
  ];

  String _scopeLabel(GlossaryScope s) => switch (s) {
    GlossaryScope.room => '当前房间',
    GlossaryScope.streamer => '主播级',
    GlossaryScope.global => '全局',
  };

  String _matchModeLabel(GlossaryMatchMode m) => switch (m) {
    GlossaryMatchMode.word => '整词',
    GlossaryMatchMode.contains => '包含/表情',
    GlossaryMatchMode.exact => '整句',
    GlossaryMatchMode.regex => '正则',
    GlossaryMatchMode.keepOriginal => '原样保留',
  };

  Future<void> _addEntry({
    String? overrideSrc,
    String? overrideDst,
    String? overrideLang,
    GlossaryMatchMode? overrideMode,
  }) async {
    final src = (overrideSrc ?? _srcCtrl.text).trim();
    final mode = overrideMode ?? (overrideSrc == null ? _newMatchMode : GlossaryMatchMode.word);
    final rawDst = (overrideDst ?? _dstCtrl.text).trim();
    final dst = mode == GlossaryMatchMode.keepOriginal && rawDst.isEmpty ? src : rawDst;
    if (src.isEmpty || dst.isEmpty) {
      AppNavigator.toast(mode == GlossaryMatchMode.keepOriginal ? '请填写要原样保留的原文词条' : '请填写原文词条与目标译文');
      return;
    }
    if (mode == GlossaryMatchMode.regex && !GlossaryEntry.isValidRegexPattern(src)) {
      AppNavigator.toast('正则表达式无效或过于复杂（<=128 字符，禁止嵌套量词）');
      return;
    }
    final prefs = widget.host.preferences;
    final srcLang =
        overrideLang ??
        (_langFilter == 'all' ? (prefs.sourceLanguage == 'auto' ? 'en' : prefs.sourceLanguage) : _langFilter);
    final entry = GlossaryEntry(
      id: 'g-${DateTime.now().microsecondsSinceEpoch}',
      sourceTerm: src,
      targetTerm: dst,
      sourceLanguage: srcLang,
      targetLanguage: prefs.targetLanguage,
      scope: _scope,
      roomKey: _scope == GlossaryScope.room ? widget.host.activeRoomKey : '',
      streamerKey: _scope == GlossaryScope.streamer ? widget.host.activeRoomKey : '',
      caseSensitive: overrideSrc == null && _newCaseSensitive,
      matchMode: mode,
    );
    await widget.host.updatePreferences(
      prefs.copyWith(glossary: [...prefs.glossary, entry], glossaryRevision: prefs.glossaryRevision + 1),
    );
    if (overrideSrc == null) {
      _srcCtrl.clear();
      _dstCtrl.clear();
    }
    AppNavigator.toast(mode == GlossaryMatchMode.keepOriginal ? '已添加原样保留词：$src' : '已添加术语：$src -> $dst');
  }

  Future<void> _editEntry(GlossaryEntry original) async {
    final srcCtrl = TextEditingController(text: original.sourceTerm);
    final dstCtrl = TextEditingController(text: original.targetTerm);
    var scope = original.scope;
    var caseSensitive = original.caseSensitive;
    var matchMode = original.matchMode;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('编辑术语词条'),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: srcCtrl,
                    decoration: InputDecoration(
                      labelText: matchMode == GlossaryMatchMode.regex ? '正则表达式' : '原文词条 / 表情 / 符号',
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: dstCtrl,
                    enabled: matchMode != GlossaryMatchMode.keepOriginal,
                    decoration: InputDecoration(
                      labelText: matchMode == GlossaryMatchMode.keepOriginal
                          ? '译文（原样保留模式无需填写）'
                          : (matchMode == GlossaryMatchMode.regex ? r'替换译文（支持 $1..$9）' : '目标译文'),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final mode in GlossaryMatchMode.values)
                        ChoiceChip(
                          label: Text(_matchModeLabel(mode)),
                          selected: matchMode == mode,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => setLocal(() => matchMode = mode),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  LiveSlidingSegmentBar<GlossaryScope>(
                    selected: scope,
                    options: const [
                      LiveSegmentOption(value: GlossaryScope.room, label: '当前房间'),
                      LiveSegmentOption(value: GlossaryScope.streamer, label: '主播级'),
                      LiveSegmentOption(value: GlossaryScope.global, label: '全局'),
                    ],
                    onChanged: (v) => setLocal(() => scope = v),
                  ),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('区分大小写'),
                    value: caseSensitive,
                    onChanged: (v) => setLocal(() => caseSensitive = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('取消')),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('保存')),
          ],
        ),
      ),
    );
    final nextSrc = srcCtrl.text.trim();
    final rawNextDst = dstCtrl.text.trim();
    final nextDst = matchMode == GlossaryMatchMode.keepOriginal && rawNextDst.isEmpty ? nextSrc : rawNextDst;
    srcCtrl.dispose();
    dstCtrl.dispose();
    if (confirmed != true || nextSrc.isEmpty || nextDst.isEmpty) return;
    if (matchMode == GlossaryMatchMode.regex && !GlossaryEntry.isValidRegexPattern(nextSrc)) {
      AppNavigator.toast('正则表达式无效或过于复杂，未保存');
      return;
    }
    final prefs = widget.host.preferences;
    final updated = [
      for (final e in prefs.glossary)
        if (e.id == original.id)
          e.copyWith(
            sourceTerm: nextSrc,
            targetTerm: nextDst,
            scope: scope,
            roomKey: scope == GlossaryScope.room ? (e.roomKey.isNotEmpty ? e.roomKey : widget.host.activeRoomKey) : '',
            streamerKey: scope == GlossaryScope.streamer
                ? (e.streamerKey.isNotEmpty ? e.streamerKey : widget.host.activeRoomKey)
                : '',
            caseSensitive: caseSensitive,
            matchMode: matchMode,
          )
        else
          e,
    ];
    await widget.host.updatePreferences(
      prefs.copyWith(glossary: updated, glossaryRevision: prefs.glossaryRevision + 1),
    );
    AppNavigator.toast('已更新术语：$nextSrc -> $nextDst');
  }

  Future<void> _deleteEntry(GlossaryEntry target) async {
    final prefs = widget.host.preferences;
    final next = prefs.glossary.where((e) => e.id != target.id).toList();
    await widget.host.updatePreferences(prefs.copyWith(glossary: next, glossaryRevision: prefs.glossaryRevision + 1));
  }

  Future<void> _toggleBuiltInMaster(bool enabled) async {
    final prefs = widget.host.preferences;
    await widget.host.updatePreferences(
      prefs.copyWith(builtInSlangEnabled: enabled, glossaryRevision: prefs.glossaryRevision + 1),
    );
  }

  Future<void> _toggleSlangPack(SlangPackCategory cat, bool enabled) async {
    final prefs = widget.host.preferences;
    final next = List<String>.of(prefs.enabledSlangPacks);
    if (enabled) {
      if (!next.contains(cat.id)) next.add(cat.id);
    } else {
      next.remove(cat.id);
    }
    await widget.host.updatePreferences(
      prefs.copyWith(enabledSlangPacks: next, glossaryRevision: prefs.glossaryRevision + 1),
    );
  }

  Future<void> _exportGlossary({required bool asJson}) async {
    final entries = widget.host.preferences.glossary;
    final payload = asJson
        ? const JsonEncoder.withIndent('  ').convert([for (final e in entries) e.toJson()])
        : GlossaryTermProtector.exportPlainText(entries);
    await Clipboard.setData(ClipboardData(text: payload));
    AppNavigator.toast('已导出 ${entries.length} 条术语（${asJson ? 'JSON' : '纯文本'}）到剪贴板');
  }

  Future<void> _showBatchImportDialog() async {
    final ctrl = TextEditingController();
    var conflict = 'keep';
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    final rawClip = clip?.text?.trim() ?? '';
    if (rawClip.isNotEmpty &&
        (rawClip.startsWith('[') || rawClip.startsWith('{') || rawClip.contains('=') || rawClip.contains('->'))) {
      ctrl.text = rawClip;
    }
    if (!mounted) {
      ctrl.dispose();
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('批量导入术语（JSON / 纯文本 / TSV）'),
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
                      labelText: '支持 JSON 数组 或 每行「原文 = 译文」「原文 -> 译文」',
                      hintText: 'solo player = 单排玩家\nraiding -> 抄家\n草 = 哈哈',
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

    final prefs = widget.host.preferences;
    final parsedItems =
        <({String src, String dst, String srcLang, String dstLang, GlossaryMatchMode mode, bool caseSensitive})>[];
    if (rawText.startsWith('[') || rawText.startsWith('{')) {
      try {
        final decoded = jsonDecode(rawText);
        final list = decoded is List
            ? decoded
            : (decoded is Map && decoded['entries'] is List ? decoded['entries'] as List : const <Object?>[]);
        for (final item in list) {
          if (item is! Map) continue;
          final modeName = (item['matchMode'] ?? '').toString().trim();
          final mode = GlossaryMatchMode.values.asNameMap()[modeName] ?? GlossaryMatchMode.word;
          final src = (item['sourceTerm'] ?? item['source'] ?? '').toString().trim();
          final rawDst = (item['targetTerm'] ?? item['target'] ?? '').toString().trim();
          final dst = rawDst.isEmpty && mode == GlossaryMatchMode.keepOriginal ? src : rawDst;
          if (src.isEmpty || dst.isEmpty) continue;
          if (mode == GlossaryMatchMode.regex && !GlossaryEntry.isValidRegexPattern(src)) continue;
          parsedItems.add((
            src: src,
            dst: dst,
            srcLang: (item['sourceLanguage'] ?? 'en').toString(),
            dstLang: (item['targetLanguage'] ?? prefs.targetLanguage).toString(),
            mode: mode,
            caseSensitive: item['caseSensitive'] == true,
          ));
        }
      } on Object catch (e) {
        AppNavigator.toast('JSON 格式无效：$e');
        return;
      }
    } else {
      final rows = GlossaryTermProtector.parsePlainTextImport(rawText);
      final defaultLang = _langFilter == 'all'
          ? (prefs.sourceLanguage == 'auto' ? 'en' : prefs.sourceLanguage)
          : _langFilter;
      for (final row in rows) {
        parsedItems.add((
          src: row.sourceTerm,
          dst: row.targetTerm,
          srcLang: defaultLang,
          dstLang: prefs.targetLanguage,
          mode: GlossaryMatchMode.word,
          caseSensitive: false,
        ));
      }
    }

    if (parsedItems.isEmpty) {
      AppNavigator.toast('未识别到有效词条（格式：原文 = 译文 或 JSON 数组）');
      return;
    }

    final existing = List<GlossaryEntry>.of(prefs.glossary);
    var added = 0;
    for (final item in parsedItems) {
      final dupIdx = existing.indexWhere(
        (e) => e.sourceTerm.toLowerCase() == item.src.toLowerCase() && e.matchMode == item.mode,
      );
      final entry = GlossaryEntry(
        id: 'imp-${DateTime.now().microsecondsSinceEpoch}-$added',
        sourceTerm: item.src,
        targetTerm: item.dst,
        sourceLanguage: item.srcLang,
        targetLanguage: item.dstLang,
        scope: _scope,
        roomKey: _scope == GlossaryScope.room ? widget.host.activeRoomKey : '',
        streamerKey: _scope == GlossaryScope.streamer ? widget.host.activeRoomKey : '',
        caseSensitive: item.caseSensitive,
        matchMode: item.mode,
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
  }

  Future<void> _runLiveTest() async {
    final text = _testCtrl.text.trim();
    if (text.isEmpty || _testingLive) return;
    setState(() {
      _testingLive = true;
      _liveTestResult = null;
      _liveTestMeta = null;
    });
    final res = await widget.host.quickTranslate(text);
    if (!mounted) return;
    setState(() {
      _testingLive = false;
      if (res.ok) {
        _liveTestResult = res.translated;
        _liveTestMeta = '${res.engine} · ${res.latencyMs} ms';
      } else {
        _liveTestResult = '试译失败：${res.error}';
        _liveTestMeta = res.engine;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final pal = StudioTranslatePalette.of(context);
    return ListenableBuilder(
      listenable: widget.host,
      builder: (context, _) {
        final prefs = widget.host.preferences;
        final activeBuiltInCount = prefs.builtInSlangEnabled
            ? BuiltInSlangCatalog.resolveEnabled(
                enabledCategoryIds: prefs.enabledSlangPacks,
                sourceLanguage: 'auto',
                targetLanguage: 'zh-CN',
              ).length
            : 0;
        return Column(
          key: const ValueKey('glossary-manager-sheet'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LiveSlidingSegmentBar<_GlossarySection>(
                    selected: _section,
                    options: [
                      LiveSegmentOption(value: _GlossarySection.custom, label: '自定义 (${prefs.glossary.length})'),
                      LiveSegmentOption(value: _GlossarySection.builtIn, label: '黑话词库 ($activeBuiltInCount)'),
                      const LiveSegmentOption(value: _GlossarySection.tester, label: '试译预览'),
                    ],
                    onChanged: (s) => setState(() => _section = s),
                  ),
                ],
              ),
            ),
            Expanded(
              child: switch (_section) {
                _GlossarySection.custom => _buildCustomTab(context, pal, prefs),
                _GlossarySection.builtIn => _buildBuiltInTab(context, pal, prefs),
                _GlossarySection.tester => _buildTesterTab(context, pal, prefs),
              },
            ),
          ],
        );
      },
    );
  }

  Widget _buildCustomTab(BuildContext context, StudioTranslatePalette pal, TranslationPreferences prefs) {
    final all = prefs.glossary;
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
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '优先级：当前房间 > 主播级 > 全局 > 内置黑话 · 离线与云端均自动保护术语',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: pal.sub),
              ),
              const SizedBox(height: 8),
              LiveSlidingSegmentBar<GlossaryScope>(
                selected: _scope,
                options: [
                  LiveSegmentOption(
                    value: GlossaryScope.room,
                    label: '房间 (${all.where((e) => e.scope == GlossaryScope.room).length})',
                  ),
                  LiveSegmentOption(
                    value: GlossaryScope.streamer,
                    label: '主播 (${all.where((e) => e.scope == GlossaryScope.streamer).length})',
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
                  hintText: '搜索自定义术语…',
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
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: switch (_newMatchMode) {
                          GlossaryMatchMode.contains => '表情/符号（如 💀 / o7）',
                          GlossaryMatchMode.regex => r'正则（如 ^\+([0-9]+)$）',
                          GlossaryMatchMode.keepOriginal => '保留词（如 @Caedrel）',
                          GlossaryMatchMode.exact => '整句词（如 +2 / W）',
                          GlossaryMatchMode.word => '原文（如 Pog / 草）',
                        },
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TextField(
                      controller: _dstCtrl,
                      enabled: _newMatchMode != GlossaryMatchMode.keepOriginal,
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: _newMatchMode == GlossaryMatchMode.keepOriginal
                            ? '原样保留不翻译'
                            : (_newMatchMode == GlossaryMatchMode.regex ? r'译文（支持 $1）' : '译文（如 太秀了 / 哈哈）'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  FilledButton(onPressed: () => unawaited(_addEntry()), child: const Text('新增')),
                ],
              ),
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final mode in GlossaryMatchMode.values) ...[
                      ChoiceChip(
                        key: ValueKey('glossary-mode-${mode.name}'),
                        label: Text(_matchModeLabel(mode)),
                        selected: _newMatchMode == mode,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => setState(() => _newMatchMode = mode),
                      ),
                      const SizedBox(width: 6),
                    ],
                    FilterChip(
                      label: const Text('区分大小写'),
                      selected: _newCaseSensitive,
                      visualDensity: VisualDensity.compact,
                      onSelected: (v) => setState(() => _newCaseSensitive = v),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Text(
                    '${_scopeLabel(_scope)}暂无自定义术语（可在「黑话词库」一键覆盖或上方新增）',
                    textAlign: TextAlign.center,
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
                      title: Text(
                        item.matchMode == GlossaryMatchMode.keepOriginal
                            ? '${item.sourceTerm}  (原样保留)'
                            : '${item.sourceTerm}  ->  ${item.targetTerm}',
                      ),
                      subtitle: Text(
                        '${item.sourceLanguage} -> ${item.targetLanguage} · ${_scopeLabel(item.scope)}'
                        '${item.matchMode != GlossaryMatchMode.word ? ' · ${_matchModeLabel(item.matchMode)}' : ''}'
                        '${item.caseSensitive ? ' · 区分大小写' : ''}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: pal.sub),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: '编辑术语',
                            icon: const Icon(AppIcons.edit, size: 18),
                            onPressed: () => unawaited(_editEntry(item)),
                          ),
                          IconButton(
                            tooltip: '删除术语',
                            icon: const Icon(AppIcons.delete, size: 18),
                            onPressed: () => unawaited(_deleteEntry(item)),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => unawaited(_showBatchImportDialog()),
                  child: const Text('导入词表', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.tonal(
                  onPressed: all.isEmpty ? null : () => unawaited(_exportGlossary(asJson: false)),
                  child: const Text('导出文本', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: all.isEmpty ? null : () => unawaited(_exportGlossary(asJson: true)),
                child: const Text('JSON', maxLines: 1),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBuiltInTab(BuildContext context, StudioTranslatePalette pal, TranslationPreferences prefs) {
    final enabledPacks = prefs.enabledSlangPacks.toSet();
    final q = _builtInQuery.trim().toLowerCase();
    final entries = BuiltInSlangCatalog.all.where((e) {
      if (_builtInCatFilter != null && e.category != _builtInCatFilter) return false;
      if (q.isNotEmpty && !e.sourceTerm.toLowerCase().contains(q) && !e.targetTerm.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: pal.canvas,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: pal.line),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '内置直播/游戏黑话与表情符号保护 (${BuiltInSlangCatalog.all.length} 词)',
                            style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            '覆盖 Twitch / FPS / MOBA / VTuber / 韩语黑话 + Unicode Emoji、颜文字、7TV/BTTV 表情词与 @提及 原样保护',
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: pal.sub),
                          ),
                        ],
                      ),
                    ),
                    Switch(value: prefs.builtInSlangEnabled, onChanged: (v) => unawaited(_toggleBuiltInMaster(v))),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final cat in SlangPackCategory.values)
                    FilterChip(
                      label: Text('${cat.label} (${BuiltInSlangCatalog.countForCategory(cat)})'),
                      selected: prefs.builtInSlangEnabled && enabledPacks.contains(cat.id),
                      visualDensity: VisualDensity.compact,
                      onSelected: prefs.builtInSlangEnabled ? (v) => unawaited(_toggleSlangPack(cat, v)) : null,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText: '搜索内置黑话、表情或颜文字（如 💀 / o7 / xdd / 草）…',
                        prefixIcon: Icon(AppIcons.search, size: 18),
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (v) => setState(() => _builtInQuery = v),
                    ),
                  ),
                  if (_builtInCatFilter != null) ...[
                    const SizedBox(width: 6),
                    TextButton(onPressed: () => setState(() => _builtInCatFilter = null), child: const Text('全部')),
                  ],
                ],
              ),
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    ChoiceChip(
                      label: const Text('全部分类'),
                      selected: _builtInCatFilter == null,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => _builtInCatFilter = null),
                    ),
                    const SizedBox(width: 6),
                    for (final cat in SlangPackCategory.values) ...[
                      ChoiceChip(
                        label: Text(cat.label),
                        selected: _builtInCatFilter == cat,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => setState(() => _builtInCatFilter = cat),
                      ),
                      const SizedBox(width: 6),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            itemCount: entries.length,
            separatorBuilder: (_, _) => Divider(height: 1, color: pal.line.withValues(alpha: 0.45)),
            itemBuilder: (_, i) {
              final item = entries[i];
              final active = prefs.builtInSlangEnabled && enabledPacks.contains(item.category.id);
              return ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '${item.sourceTerm}  ->  ${item.targetTerm}',
                  style: TextStyle(color: active ? null : pal.sub),
                ),
                subtitle: Text(
                  '${item.category.label} · ${item.sourceLanguage.toUpperCase()}'
                  '${item.exactMessageOnly ? ' · 独立词触发' : ' · 句中保护'}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: pal.sub),
                ),
                trailing: TextButton(
                  onPressed: () => unawaited(
                    _addEntry(
                      overrideSrc: item.sourceTerm,
                      overrideDst: item.targetTerm,
                      overrideLang: item.sourceLanguage,
                    ),
                  ),
                  child: const Text('自定义覆盖'),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildTesterTab(BuildContext context, StudioTranslatePalette pal, TranslationPreferences prefs) {
    final userEntries = GlossaryResolver.resolveEntries(
      entries: prefs.glossary,
      sourceLanguage: 'auto',
      targetLanguage: prefs.targetLanguage,
      roomKey: widget.host.activeRoomKey,
    );
    final userGlossary = GlossaryResolver.resolve(
      entries: prefs.glossary,
      sourceLanguage: 'auto',
      targetLanguage: prefs.targetLanguage,
      roomKey: widget.host.activeRoomKey,
    );
    final raw = _testCtrl.text.trim();
    final exact = GlossaryTermProtector.matchExact(
      cleanedText: raw,
      userGlossary: userGlossary,
      userGlossaryEntries: userEntries,
      sourceLanguage: 'auto',
      targetLanguage: prefs.targetLanguage,
      builtInSlangEnabled: prefs.builtInSlangEnabled,
      enabledSlangPacks: prefs.enabledSlangPacks,
    );
    final protected = GlossaryTermProtector.protect(
      text: raw,
      userGlossary: userGlossary,
      userGlossaryEntries: userEntries,
      sourceLanguage: 'auto',
      targetLanguage: prefs.targetLanguage,
      builtInSlangEnabled: prefs.builtInSlangEnabled,
      enabledSlangPacks: prefs.enabledSlangPacks,
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      children: [
        Text(
          '输入任意外语弹幕或主播台词，实时查看术语/黑话命中情况，并调用当前引擎实测译文：',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: pal.sub),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _testCtrl,
          minLines: 2,
          maxLines: 3,
          decoration: const InputDecoration(labelText: '测试原句', border: OutlineInputBorder(), isDense: true),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < _samplePhrases.length; i++) ...[
                ActionChip(
                  label: Text('示例 ${i + 1}'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    _testCtrl.text = _samplePhrases[i];
                    setState(() {
                      _liveTestResult = null;
                      _liveTestMeta = null;
                    });
                  },
                ),
                const SizedBox(width: 6),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: pal.canvas,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: pal.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('术语/黑话命中状态', style: Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              if (exact != null)
                Text(
                  '0ms 整句直出：$raw -> $exact',
                  style: TextStyle(color: pal.blue, fontWeight: FontWeight.w600),
                )
              else if (protected.matchedTerms.isEmpty)
                Text('未命中特定术语/黑话，将交由当前翻译引擎常规翻译。', style: TextStyle(color: pal.sub))
              else ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final m in protected.matchedTerms)
                      Chip(
                        label: Text('${m.source} -> ${m.target}'),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: _testingLive ? null : () => unawaited(_runLiveTest()),
          icon: _testingLive
              ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(AppIcons.settingsLanguage, size: 18),
          label: Text(_testingLive ? '正在调用当前引擎翻译…' : '用当前引擎实测整句翻译'),
        ),
        if (_liveTestResult != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: pal.blue.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: pal.blue.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _liveTestResult!,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                ),
                if (_liveTestMeta != null && _liveTestMeta!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(_liveTestMeta!, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: pal.sub)),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}
