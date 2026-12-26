import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/shared/translate/translation_host.dart';

/// Dialog for configuring Cloud BYOK provider preset, API key, endpoint, and model.
Future<void> showCloudProviderDialog(BuildContext context, TranslationHost host) async {
  final initial = host.cloudSelection;
  final currentKey = await host.store.translation.secrets.readApiKey(initial.textProviderKey) ?? '';
  final currentEp = await host.store.translation.secrets.readCustomEndpoint(initial.textProviderKey) ?? '';
  if (!context.mounted) return;

  var preset = initial.textPreset;
  var useDeepL = initial.useDeepL;
  final keyCtrl = TextEditingController(text: currentKey);
  final epCtrl = TextEditingController(text: currentEp);
  final modelCtrl = TextEditingController(text: initial.textModel);
  final speechModelCtrl = TextEditingController(text: initial.speechModel);

  try {
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          key: const ValueKey('cloud-provider-dialog'),
          title: const Text('配置云端服务商 (BYOK)'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: useDeepL ? 'deepl' : preset.name,
                  decoration: const InputDecoration(labelText: '预设服务商', border: OutlineInputBorder(), isDense: true),
                  items: [
                    for (final p in OpenAiProviderPreset.values)
                      DropdownMenuItem(value: p.name, child: Text(p.displayName)),
                    const DropdownMenuItem(value: 'deepl', child: Text('DeepL API')),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() {
                      if (v == 'deepl') {
                        useDeepL = true;
                        modelCtrl.text = 'deepl-api';
                      } else {
                        useDeepL = false;
                        preset = OpenAiProviderPreset.values.firstWhere((e) => e.name == v);
                        modelCtrl.text = preset.defaultModel;
                      }
                    });
                  },
                ),
                TextField(
                  controller: keyCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: !useDeepL && !preset.requiresApiKey ? 'API Key（本机服务可留空）' : 'API Key（仅存本机加密库）',
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                TextField(
                  controller: epCtrl,
                  decoration: InputDecoration(
                    labelText: '自定义 Base URL（留空使用官方预设）',
                    hintText: useDeepL ? 'https://api-free.deepl.com/v2' : preset.defaultBaseUrl,
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                TextField(
                  controller: modelCtrl,
                  decoration: const InputDecoration(labelText: '文本翻译模型', border: OutlineInputBorder(), isDense: true),
                ),
                if (!useDeepL &&
                    (preset == OpenAiProviderPreset.opencodeGo || preset == OpenAiProviderPreset.opencodeGoFast))
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ActionChip(
                        label: const Text('deepseek-v4.1-flash'),
                        onPressed: () => setState(() => modelCtrl.text = 'deepseek-v4.1-flash'),
                      ),
                      ActionChip(
                        label: const Text('deepseek-v4.1-flash-fast'),
                        onPressed: () => setState(() => modelCtrl.text = 'deepseek-v4.1-flash-fast'),
                      ),
                    ],
                  ),
                if (!useDeepL && preset == OpenAiProviderPreset.llamaServer)
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ActionChip(
                        label: const Text('本机 :18080'),
                        onPressed: () => setState(() => epCtrl.text = 'http://127.0.0.1:18080/v1'),
                      ),
                      ActionChip(
                        label: const Text('本机 :8080'),
                        onPressed: () => setState(() => epCtrl.text = 'http://127.0.0.1:8080/v1'),
                      ),
                    ],
                  ),
                if (!useDeepL)
                  TextField(
                    controller: speechModelCtrl,
                    decoration: const InputDecoration(
                      labelText: '语音识别模型（如 whisper-1）',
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
      ),
    );
    if (saved == true) {
      final resolvedModel = modelCtrl.text.trim().isEmpty
          ? (useDeepL ? 'deepl-api' : preset.defaultModel)
          : modelCtrl.text.trim();
      await host.saveCloudConfig(
        selection: initial.copyWith(
          textPreset: preset,
          useDeepL: useDeepL,
          textModel: resolvedModel,
          speechModel: speechModelCtrl.text.trim(),
        ),
        apiKey: keyCtrl.text,
        customEndpoint: epCtrl.text,
      );
    }
  } finally {
    keyCtrl.dispose();
    epCtrl.dispose();
    modelCtrl.dispose();
    speechModelCtrl.dispose();
  }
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
