import 'dart:async';

import 'package:flutter/services.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/shared/translate/translation_host.dart';

/// Provider configuration with isolated drafts and a real encrypted-store save.
class TranslationCloudConfigDialog extends StatefulWidget {
  /// Creates the cloud editor used by settings and existing dialog callers.
  const new({required this.host, super.key});

  /// Application host owning cloud configuration and local secrets.
  final TranslationHost host;

  @override
  State<TranslationCloudConfigDialog> createState() => _TranslationCloudConfigDialogState();
}

class _TranslationCloudConfigDialogState extends State<TranslationCloudConfigDialog> {
  final TextEditingController _key = TextEditingController();
  final TextEditingController _endpoint = TextEditingController();
  final TextEditingController _model = TextEditingController();
  final TextEditingController _speech = TextEditingController();
  final Map<String, ({String key, String endpoint, String model})> _drafts = {};
  late OpenAiProviderPreset _preset;
  late bool _deepL;
  bool _loading = true;
  bool _saving = false;
  bool _loadFailed = false;
  bool _visibleKey = false;
  String? _error;
  int _loadEpoch = 0;

  String get _provider => _deepL ? 'deepl' : _preset.name;

  @override
  void initState() {
    super.initState();
    final initial = widget.host.cloudSelection;
    _preset = initial.textPreset;
    _deepL = initial.useDeepL;
    _model.text = initial.textModel;
    _speech.text = initial.speechModel;
    unawaited(_loadProvider());
  }

  Future<void> _loadProvider() async {
    final epoch = ++_loadEpoch;
    final provider = _provider;
    try {
      final secrets = widget.host.store.translation.secrets;
      final key = await secrets.readApiKey(provider) ?? '';
      final endpoint = await secrets.readCustomEndpoint(provider) ?? '';
      if (!mounted || epoch != _loadEpoch) return;
      setState(() {
        _key.text = key;
        _endpoint.text = endpoint;
        _loading = false;
        _loadFailed = false;
      });
    } on Object catch (error) {
      if (!mounted || epoch != _loadEpoch) return;
      setState(() {
        _error = TranslationSyncIsolation.redactDiagnostic(error.toString());
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  void _choose(String provider) {
    if (_saving || provider == _provider) return;
    if (!_loading && !_loadFailed) {
      _drafts[_provider] = (key: _key.text, endpoint: _endpoint.text, model: _model.text);
    }
    ++_loadEpoch;
    setState(() {
      _deepL = provider == 'deepl';
      if (!_deepL) _preset = OpenAiProviderPreset.values.firstWhere((preset) => preset.name == provider);
      final draft = _drafts[provider];
      _key.text = draft?.key ?? '';
      _endpoint.text = draft?.endpoint ?? '';
      _model.text = draft?.model ?? (_deepL ? 'deepl-api' : _preset.defaultModel);
      _loading = draft == null;
      _loadFailed = false;
      _visibleKey = false;
      _error = null;
    });
    if (_loading) unawaited(_loadProvider());
  }

  Future<void> _paste() async {
    final provider = _provider;
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      if (!mounted || _loading || _saving || provider != _provider) return;
      if (data?.text != null) setState(() => _key.text = data!.text!.trim());
    } on Object catch (error) {
      if (mounted) setState(() => _error = TranslationSyncIsolation.redactDiagnostic(error.toString()));
    }
  }

  Future<void> _save() async {
    if (_loading || _loadFailed || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.host.saveCloudConfig(
        selection: widget.host.cloudSelection.copyWith(
          textPreset: _preset,
          useDeepL: _deepL,
          textModel: _model.text.trim().isEmpty ? (_deepL ? 'deepl-api' : _preset.defaultModel) : _model.text.trim(),
          speechModel: _speech.text.trim(),
        ),
        apiKey: _key.text.trim(),
        customEndpoint: _endpoint.text.trim(),
      );
      if (mounted) Navigator.of(context).pop();
    } on Object catch (error) {
      if (mounted) setState(() => _error = TranslationSyncIsolation.redactDiagnostic(error.toString()));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _key.dispose();
    _endpoint.dispose();
    _model.dispose();
    _speech.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disabled = _loading || _saving || _loadFailed;
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        key: const ValueKey('cloud-provider-dialog'),
        title: const Text('云端 API · 服务商与模型'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                Text('常用预设', style: Theme.of(context).textTheme.labelLarge),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final option in const [
                      (OpenAiProviderPreset.opencodeGoFast, 'OpenCode Go (DeepSeek 1214 Fast)'),
                      (OpenAiProviderPreset.opencodeGo, 'OpenCode Go (DeepSeek 1214)'),
                      (OpenAiProviderPreset.deepseek, 'DeepSeek'),
                    ])
                      ChoiceChip(
                        selected: !_deepL && _preset == option.$1,
                        label: Text(option.$2),
                        onSelected: _saving ? null : (_) => _choose(option.$1.name),
                      ),
                  ],
                ),
                DropdownButtonFormField<String>(
                  key: ValueKey('cloud-preset-$_provider'),
                  initialValue: _provider,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '全部服务商', border: OutlineInputBorder()),
                  items: [
                    for (final preset in OpenAiProviderPreset.values)
                      DropdownMenuItem(
                        value: preset.name,
                        child: Text(preset.displayName, overflow: TextOverflow.ellipsis),
                      ),
                    const DropdownMenuItem(value: 'deepl', child: Text('DeepL API')),
                  ],
                  onChanged: _saving
                      ? null
                      : (value) {
                          if (value != null) _choose(value);
                        },
                ),
                if (_loading) const LinearProgressIndicator(),
                TextField(
                  controller: _key,
                  enabled: !disabled,
                  obscureText: !_visibleKey,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: !_deepL && !_preset.requiresApiKey ? 'API Key（本机服务可留空）' : 'API Key',
                    helperText: '仅存本机加密库 · 不参与配置同步',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      tooltip: '粘贴 API Key',
                      onPressed: disabled ? null : () => unawaited(_paste()),
                      icon: const Icon(AppIcons.copy),
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: disabled ? null : () => setState(() => _visibleKey = !_visibleKey),
                    child: Text(_visibleKey ? '隐藏 Key' : '显示 Key'),
                  ),
                ),
                TextField(
                  controller: _endpoint,
                  enabled: !disabled,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: '自定义 Base URL',
                    helperText: '留空使用服务商默认端点',
                    hintText: _deepL ? 'https://api-free.deepl.com/v2' : _preset.defaultBaseUrl,
                    border: const OutlineInputBorder(),
                  ),
                ),
                TextField(
                  controller: _model,
                  enabled: !disabled && !_deepL,
                  decoration: const InputDecoration(labelText: '文本翻译模型', border: OutlineInputBorder()),
                ),
                if (!_deepL && _preset == OpenAiProviderPreset.llamaServer)
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final port in const [18080, 8080])
                        ActionChip(
                          label: Text('本机 :$port'),
                          onPressed: disabled ? null : () => _endpoint.text = 'http://127.0.0.1:$port/v1',
                        ),
                    ],
                  ),
                if (!_deepL)
                  TextField(
                    controller: _speech,
                    enabled: !disabled,
                    decoration: const InputDecoration(
                      labelText: '语音识别模型',
                      helperText: '例如 whisper-1；端点需提供 Whisper 接口',
                      border: OutlineInputBorder(),
                    ),
                  ),
                if (_error != null)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: scheme.errorContainer, borderRadius: BorderRadius.circular(12)),
                    child: Text(
                      _error!,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onErrorContainer),
                    ),
                  ),
                if (_loadFailed)
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _loading = true;
                        _error = null;
                      });
                      unawaited(_loadProvider());
                    },
                    child: const Text('重试读取本机凭据'),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: _saving ? null : () => Navigator.of(context).pop(), child: const Text('取消')),
          FilledButton(onPressed: disabled ? null : () => unawaited(_save()), child: Text(_saving ? '保存中…' : '保存')),
        ],
      ),
    );
  }
}
