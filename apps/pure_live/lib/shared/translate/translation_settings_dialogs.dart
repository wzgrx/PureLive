import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/translate/translation_cloud_config_dialog.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_models.dart';

/// Opens the provider editor with per-provider device-local credential drafts.
Future<void> showCloudProviderDialog(BuildContext context, TranslationHost host) => showDialog<void>(
  context: context,
  builder: (_) => TranslationCloudConfigDialog(host: host),
);

/// Selects a language explicitly; dismissal preserves the existing preference.
Future<void> showTranslationLanguagePicker(BuildContext context, TranslationHost host, {bool source = false}) async {
  final selected = source ? host.preferences.sourceLanguage : host.preferences.targetLanguage;
  final languages = source ? translationSourceLanguages : translationTargetLanguages;
  final choice = await showLiveFluidSheet<String>(
    context,
    title: source ? '选择源语言' : '选择目标语言',
    body: (sheetContext) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final entry in languages.entries)
          ListTile(
            selected: entry.key == selected,
            title: Text(entry.value),
            trailing: entry.key == selected ? const Icon(AppIcons.selected) : null,
            onTap: () => Navigator.of(sheetContext).pop(entry.key),
          ),
      ],
    ),
  );
  if (choice == null || !context.mounted) return;
  await host.updatePreferences(
    source ? host.preferences.copyWith(sourceLanguage: choice) : host.preferences.copyWith(targetLanguage: choice),
  );
}

/// Dialog for configuring device-local LAN Companion host & pairing token.
Future<void> showCompanionConfigDialog(BuildContext context, TranslationHost host) async {
  final creds = await host.store.translation.secrets.readCompanionCredentials();
  if (!context.mounted) return;
  final hostCtrl = TextEditingController(text: creds?.host ?? 'http://127.0.0.1:18765');
  final tokenCtrl = TextEditingController(text: creds?.token ?? '');
  final fpCtrl = TextEditingController(text: creds?.tlsFingerprint ?? '');
  try {
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('companion-config-dialog'),
        title: const Text('配置局域网翻译主机 (Companion)'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            children: [
              TextField(
                controller: hostCtrl,
                decoration: const InputDecoration(
                  labelText: '主机地址 (回环 HTTP 或局域网 HTTPS)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              TextField(
                controller: tokenCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: '配对密钥（仅存本机）', border: OutlineInputBorder(), isDense: true),
              ),
              TextField(
                controller: fpCtrl,
                decoration: const InputDecoration(
                  labelText: 'TLS SHA-256 指纹（可选）',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('保存')),
        ],
      ),
    );
    if (saved == true) {
      await host.saveCompanionConfig(host: hostCtrl.text, token: tokenCtrl.text, tlsFingerprint: fpCtrl.text);
    }
  } finally {
    hostCtrl.dispose();
    tokenCtrl.dispose();
    fpCtrl.dispose();
  }
}

/// Dialog for managing scoped glossary entries (`room > streamer > global`).
Future<void> showGlossaryEditorDialog(BuildContext context, TranslationHost host) async {
  final srcCtrl = TextEditingController();
  final tgtCtrl = TextEditingController();
  var scope = GlossaryScope.global;
  try {
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          final entries = host.preferences.glossary;
          return AlertDialog(
            key: const ValueKey('glossary-editor-dialog'),
            title: Text('术语表（共 ${entries.length} 条 · 房间 > 主播 > 全局）'),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    Row(
                      spacing: 8,
                      children: [
                        Expanded(
                          child: TextField(
                            key: const ValueKey('glossary-src-input'),
                            controller: srcCtrl,
                            decoration: const InputDecoration(
                              labelText: '原词',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        Expanded(
                          child: TextField(
                            key: const ValueKey('glossary-tgt-input'),
                            controller: tgtCtrl,
                            decoration: const InputDecoration(
                              labelText: '指定译法',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<GlossaryScope>(
                            initialValue: scope,
                            decoration: const InputDecoration(
                              labelText: '作用域',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: const [
                              DropdownMenuItem(value: GlossaryScope.global, child: Text('全局')),
                              DropdownMenuItem(value: GlossaryScope.streamer, child: Text('主播')),
                              DropdownMenuItem(value: GlossaryScope.room, child: Text('本房间')),
                            ],
                            onChanged: (v) {
                              if (v != null) setState(() => scope = v);
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          key: const ValueKey('glossary-add-btn'),
                          onPressed: () async {
                            final src = srcCtrl.text.trim();
                            final tgt = tgtCtrl.text.trim();
                            if (src.isEmpty || tgt.isEmpty) return;
                            final item = GlossaryEntry(
                              id: 'g-${DateTime.now().microsecondsSinceEpoch}',
                              sourceTerm: src,
                              targetTerm: tgt,
                              sourceLanguage: host.preferences.sourceLanguage,
                              targetLanguage: host.preferences.targetLanguage,
                              scope: scope,
                              roomKey: scope == GlossaryScope.room ? host.activeRoomKey : '',
                            );
                            await host.updatePreferences(
                              host.preferences.copyWith(
                                glossary: [...entries, item],
                                glossaryRevision: host.preferences.glossaryRevision + 1,
                              ),
                            );
                            srcCtrl.clear();
                            tgtCtrl.clear();
                            setState(() {});
                          },
                          child: const Text('添加'),
                        ),
                      ],
                    ),
                    const Divider(),
                    if (entries.isEmpty)
                      const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('暂无术语，可添加专有名词或梗词。'))
                    else
                      for (final e in entries)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text('${e.sourceTerm} → ${e.targetTerm}'),
                          subtitle: Text('${e.scope.name} · ${e.sourceLanguage} → ${e.targetLanguage}'),
                          trailing: IconButton(
                            icon: const Icon(AppIcons.delete, size: 18),
                            onPressed: () async {
                              await host.updatePreferences(
                                host.preferences.copyWith(
                                  glossary: entries.where((x) => x.id != e.id).toList(),
                                  glossaryRevision: host.preferences.glossaryRevision + 1,
                                ),
                              );
                              setState(() {});
                            },
                          ),
                        ),
                  ],
                ),
              ),
            ),
            actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('完成'))],
          );
        },
      ),
    );
  } finally {
    srcCtrl.dispose();
    tgtCtrl.dispose();
  }
}

/// Dialog for editing session & daily cloud translation budget caps (in USD cents).
Future<void> showBudgetCapDialog(BuildContext context, TranslationHost host) async {
  final sessionCtrl = TextEditingController(text: '${host.preferences.sessionBudgetCents}');
  final dailyCtrl = TextEditingController(text: '${host.preferences.dailyBudgetCents}');
  try {
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('云端翻译预算上限（美分，0=不限）'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            TextField(
              controller: sessionCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: '单场会话上限（美分）', border: OutlineInputBorder(), isDense: true),
            ),
            TextField(
              controller: dailyCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: '每日累计上限（美分）', border: OutlineInputBorder(), isDense: true),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('保存')),
        ],
      ),
    );
    if (saved == true) {
      final s = int.tryParse(sessionCtrl.text.trim()) ?? host.preferences.sessionBudgetCents;
      final d = int.tryParse(dailyCtrl.text.trim()) ?? host.preferences.dailyBudgetCents;
      await host.updatePreferences(host.preferences.copyWith(sessionBudgetCents: s, dailyBudgetCents: d));
    }
  } finally {
    sessionCtrl.dispose();
    dailyCtrl.dispose();
  }
}
