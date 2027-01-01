import 'dart:async';

import 'package:flutter/services.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_host_helpers.dart';
import 'package:pure_live/shared/translate/translation_models.dart';

/// Provider configuration with isolated text/speech drafts and real encrypted-store saves.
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
  final TextEditingController _deepLGlossary = TextEditingController();
  final TextEditingController _speech = TextEditingController();
  final TextEditingController _speechKey = TextEditingController();
  final TextEditingController _speechEndpoint = TextEditingController();
  final TextEditingController _speechWsUrl = TextEditingController();
  final Map<String, ({String key, String endpoint, String model, bool plainTextMt})> _drafts = {};
  final Map<CloudSpeechPreset, ({String key, String endpoint, String model, String wsUrl})> _speechDrafts = {};
  late OpenAiProviderPreset _preset;
  late bool _deepL;
  late bool _plainTextMtMode;
  late String _deepLModelType;
  late CloudSpeechPreset _speechPreset;
  bool _loading = true;
  bool _speechLoading = false;
  bool _saving = false;
  bool _loadFailed = false;
  bool _speechLoadFailed = false;
  bool _visibleKey = false;
  bool _visibleSpeechKey = false;
  String? _error;
  int _loadEpoch = 0;
  int _speechLoadEpoch = 0;

  String get _provider => _deepL ? 'deepl' : _preset.name;
  bool get _hasDecoupledSpeech => _speechPreset != CloudSpeechPreset.inheritTextProvider;
  bool get _supportsRealtimeWs =>
      _speechPreset.defaultRealtimeWsUrl.isNotEmpty ||
      _speechPreset.wireProtocol == SpeechWireProtocol.multipartTranscriptions;

  @override
  void initState() {
    super.initState();
    final initial = widget.host.cloudSelection;
    _preset = initial.textPreset;
    _deepL = initial.useDeepL;
    _plainTextMtMode = initial.plainTextMtMode;
    _deepLModelType = initial.deepLModelType;
    _deepLGlossary.text = initial.deepLGlossaryId;
    _speechPreset = initial.speechPreset;
    _model.text = initial.textModel;
    _speech.text = initial.speechModel.isNotEmpty ? initial.speechModel : initial.speechPreset.defaultModel;
    final rawWs = initial.toJson()['realtimeWsUrl'];
    _speechWsUrl.text = rawWs is String ? rawWs : '';
    unawaited(_loadProvider());
    if (_hasDecoupledSpeech) {
      _speechLoading = true;
      unawaited(_loadSpeechProvider());
    }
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

  Future<void> _loadSpeechProvider() async {
    final epoch = ++_speechLoadEpoch;
    final preset = _speechPreset;
    if (preset == CloudSpeechPreset.inheritTextProvider) {
      if (!mounted) return;
      setState(() {
        _speechLoading = false;
        _speechLoadFailed = false;
      });
      return;
    }
    try {
      final secrets = widget.host.store.translation.secrets;
      final secretId = speechSecretKey(CloudProviderSelection(speechPreset: preset), secrets);
      final key = await secrets.readApiKey(secretId) ?? '';
      final endpoint = await secrets.readCustomEndpoint(secretId) ?? '';
      if (!mounted || epoch != _speechLoadEpoch) return;
      setState(() {
        _speechKey.text = key;
        _speechEndpoint.text = endpoint;
        _speechLoading = false;
        _speechLoadFailed = false;
      });
    } on Object catch (error) {
      if (!mounted || epoch != _speechLoadEpoch) return;
      setState(() {
        _error = TranslationSyncIsolation.redactDiagnostic(error.toString());
        _speechLoading = false;
        _speechLoadFailed = true;
      });
    }
  }

  void _choose(String provider) {
    if (_saving || provider == _provider) return;
    if (!_loading && !_loadFailed) {
      _drafts[_provider] = (
        key: _key.text,
        endpoint: _endpoint.text,
        model: _model.text,
        plainTextMt: _plainTextMtMode,
      );
    }
    ++_loadEpoch;
    setState(() {
      _deepL = provider == 'deepl';
      if (!_deepL) _preset = OpenAiProviderPreset.values.firstWhere((preset) => preset.name == provider);
      final draft = _drafts[provider];
      _key.text = draft?.key ?? '';
      _endpoint.text = draft?.endpoint ?? '';
      _model.text = draft?.model ?? (_deepL ? 'deepl-api' : _preset.defaultModel);
      _plainTextMtMode = draft?.plainTextMt ?? false;
      _loading = draft == null;
      _loadFailed = false;
      _visibleKey = false;
      _error = null;
    });
    if (_loading) unawaited(_loadProvider());
  }

  void _chooseSpeech(CloudSpeechPreset preset) {
    if (_saving || preset == _speechPreset) return;
    if (!_speechLoading && !_speechLoadFailed) {
      _speechDrafts[_speechPreset] = (
        key: _speechKey.text,
        endpoint: _speechEndpoint.text,
        model: _speech.text,
        wsUrl: _speechWsUrl.text,
      );
    }
    ++_speechLoadEpoch;
    final draft = _speechDrafts[preset];
    final decoupled = preset != CloudSpeechPreset.inheritTextProvider;
    setState(() {
      _speechPreset = preset;
      _speechKey.text = draft?.key ?? '';
      _speechEndpoint.text = draft?.endpoint ?? '';
      _speech.text = draft?.model ?? (decoupled ? preset.defaultModel : 'whisper-1');
      _speechWsUrl.text = draft?.wsUrl ?? '';
      _speechLoading = decoupled && draft == null;
      _speechLoadFailed = false;
      _visibleSpeechKey = false;
      _error = null;
    });
    if (_speechLoading) unawaited(_loadSpeechProvider());
  }

  Future<void> _paste({bool speech = false}) async {
    final provider = _provider;
    final speechPreset = _speechPreset;
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      if (!mounted || _saving) return;
      if (speech) {
        if (_speechLoading || speechPreset != _speechPreset) return;
        if (data?.text != null) setState(() => _speechKey.text = data!.text!.trim());
      } else {
        if (_loading || provider != _provider) return;
        if (data?.text != null) setState(() => _key.text = data!.text!.trim());
      }
    } on Object catch (error) {
      if (mounted) setState(() => _error = TranslationSyncIsolation.redactDiagnostic(error.toString()));
    }
  }

  Future<void> _save() async {
    if (_loading || _loadFailed || _speechLoading || _speechLoadFailed || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final speechModelText = _speech.text.trim();
      final resolvedSpeechModel = speechModelText.isEmpty && _hasDecoupledSpeech
          ? _speechPreset.defaultModel
          : speechModelText;
      final wsUrlText = _supportsRealtimeWs ? _speechWsUrl.text.trim() : '';
      await widget.host.saveCloudConfig(
        selection: widget.host.cloudSelection.copyWith(
          textPreset: _preset,
          useDeepL: _deepL,
          textModel: _model.text.trim().isEmpty ? (_deepL ? 'deepl-api' : _preset.defaultModel) : _model.text.trim(),
          plainTextMtMode: !_deepL && _plainTextMtMode,
          deepLModelType: _deepLModelType,
          deepLGlossaryId: _deepLGlossary.text.trim(),
          speechPreset: _speechPreset,
          speechModel: resolvedSpeechModel,
          realtimeWsUrl: wsUrlText.isNotEmpty ? wsUrlText : null,
          clearRealtimeWsUrl: wsUrlText.isEmpty,
        ),
        apiKey: _key.text.trim(),
        customEndpoint: _endpoint.text.trim(),
        speechApiKey: _hasDecoupledSpeech ? _speechKey.text.trim() : null,
        speechCustomEndpoint: _hasDecoupledSpeech ? _speechEndpoint.text.trim() : null,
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
    _deepLGlossary.dispose();
    _speech.dispose();
    _speechKey.dispose();
    _speechEndpoint.dispose();
    _speechWsUrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disabled = _loading || _saving || _loadFailed;
    final speechDisabled = _speechLoading || _saving || _speechLoadFailed;
    final saveDisabled = disabled || speechDisabled;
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
              spacing: 14,
              children: [
                Text('文本翻译常用预设', style: Theme.of(context).textTheme.labelLarge),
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
                  decoration: const InputDecoration(labelText: '全部文本翻译服务商', border: OutlineInputBorder()),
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
                    labelText: !_deepL && !_preset.requiresApiKey ? '文本 API Key（本机服务可留空）' : '文本 API Key',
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
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(labelText: '文本翻译模型', border: OutlineInputBorder()),
                ),
                if (!_deepL)
                  Builder(
                    builder: (context) {
                      final autoMt = CloudProviderSelection.isDedicatedMtModelName(_model.text, preset: _preset);
                      return SwitchListTile(
                        key: const ValueKey('cloud-plain-text-mt-switch'),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('纯文本专精翻译模式'),
                        subtitle: Text(
                          autoMt ? '已根据模型名自动启用（不附带房间元数据与上下文 JSON）' : '接入 Hunyuan-MT / 微调翻译小模型时开启，仅发送纯净待译文本',
                        ),
                        value: autoMt || _plainTextMtMode,
                        onChanged: disabled || autoMt ? null : (v) => setState(() => _plainTextMtMode = v),
                      );
                    },
                  ),
                if (_deepL) ...[
                  DropdownButtonFormField<String>(
                    key: ValueKey('cloud-deepl-model-type-$_deepLModelType'),
                    initialValue: _deepLModelType,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'DeepL 模型策略 (model_type)',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'prefer_quality_optimized',
                        child: Text('prefer_quality_optimized（质量优先 · 推荐）'),
                      ),
                      DropdownMenuItem(value: 'quality_optimized', child: Text('quality_optimized（纯质量优化）')),
                      DropdownMenuItem(value: 'latency_optimized', child: Text('latency_optimized（极速低延迟）')),
                    ],
                    onChanged: disabled
                        ? null
                        : (value) {
                            if (value != null) setState(() => _deepLModelType = value);
                          },
                  ),
                  TextField(
                    key: const ValueKey('cloud-deepl-glossary-id'),
                    controller: _deepLGlossary,
                    enabled: !disabled,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: 'DeepL 官方术语表 ID（可选）',
                      helperText: '仅在明确源语种（非自动检测）时自动附带 glossary_id',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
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
                const Divider(height: 8),
                Text('语音识别服务（可独立配置 · 与文本 LLM 解耦）', style: Theme.of(context).textTheme.labelLarge),
                DropdownButtonFormField<CloudSpeechPreset>(
                  key: ValueKey('cloud-speech-preset-${_speechPreset.name}'),
                  initialValue: _speechPreset,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: '云端语音识别服务商',
                    helperText: '例如：文本用 DeepSeek，语音独立配 Groq Whisper / 阿里云百炼 / 本机 GPU',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final preset in CloudSpeechPreset.values)
                      DropdownMenuItem(
                        value: preset,
                        child: Text(preset.displayName, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (value) {
                          if (value != null) _chooseSpeech(value);
                        },
                ),
                if (_speechLoading) const LinearProgressIndicator(),
                if (_hasDecoupledSpeech) ...[
                  TextField(
                    key: const ValueKey('cloud-speech-api-key'),
                    controller: _speechKey,
                    enabled: !speechDisabled,
                    obscureText: !_visibleSpeechKey,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: _speechPreset.requiresApiKey ? '语音服务 API Key' : '语音服务 API Key（本机可留空）',
                      helperText: _speechPreset.defaultRealtimeWsUrl.isNotEmpty
                          ? '实时 WebSocket 流式 16 kHz PCM 协议 · 凭据独立加密存储'
                          : _speechPreset.wireProtocol == SpeechWireProtocol.chatInputAudio
                          ? '使用 Chat Completions input_audio (16 kHz WAV) 协议 · 凭据独立加密存储'
                          : '使用 OpenAI Multipart Audio / Realtime 协议 · 凭据独立加密存储',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        tooltip: '粘贴语音 API Key',
                        onPressed: speechDisabled ? null : () => unawaited(_paste(speech: true)),
                        icon: const Icon(AppIcons.copy),
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: speechDisabled ? null : () => setState(() => _visibleSpeechKey = !_visibleSpeechKey),
                      child: Text(_visibleSpeechKey ? '隐藏语音 Key' : '显示语音 Key'),
                    ),
                  ),
                  TextField(
                    key: const ValueKey('cloud-speech-endpoint'),
                    controller: _speechEndpoint,
                    enabled: !speechDisabled,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    decoration: InputDecoration(
                      labelText: '语音服务自定义 Base URL',
                      helperText: '留空使用预设默认端点',
                      hintText: _speechPreset.defaultBaseUrl,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  TextField(
                    key: const ValueKey('cloud-speech-model'),
                    controller: _speech,
                    enabled: !speechDisabled,
                    decoration: InputDecoration(
                      labelText: '语音识别模型',
                      hintText: _speechPreset.defaultModel,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  if (_supportsRealtimeWs)
                    TextField(
                      key: const ValueKey('cloud-speech-ws-url'),
                      controller: _speechWsUrl,
                      enabled: !speechDisabled,
                      keyboardType: TextInputType.url,
                      autocorrect: false,
                      decoration: InputDecoration(
                        labelText: _speechPreset.defaultRealtimeWsUrl.isNotEmpty
                            ? '实时流式 WebSocket 地址（留空用官方默认）'
                            : '可选 Realtime WebSocket 地址（OpenAI GA 24 kHz）',
                        hintText: _speechPreset.defaultRealtimeWsUrl.isNotEmpty
                            ? _speechPreset.defaultRealtimeWsUrl
                            : 'wss://api.openai.com/v1/realtime',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                ] else if (!_deepL) ...[
                  TextField(
                    key: const ValueKey('cloud-speech-model'),
                    controller: _speech,
                    enabled: !disabled,
                    decoration: const InputDecoration(
                      labelText: '语音识别模型（跟随文本服务商）',
                      helperText: '例如 whisper-1；若文本服务商无语音接口，请在上方改选独立语音服务商',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  TextField(
                    key: const ValueKey('cloud-speech-ws-url'),
                    controller: _speechWsUrl,
                    enabled: !disabled,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: '可选 Realtime WebSocket 地址（留空走分片上传）',
                      hintText: 'wss://api.openai.com/v1/realtime',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
                if (_error != null)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: scheme.errorContainer, borderRadius: BorderRadius.circular(12)),
                    child: Text(
                      _error!,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onErrorContainer),
                    ),
                  ),
                if (_loadFailed || _speechLoadFailed)
                  TextButton(
                    onPressed: () {
                      setState(() {
                        if (_loadFailed) _loading = true;
                        if (_speechLoadFailed) _speechLoading = true;
                        _error = null;
                      });
                      if (_loadFailed) unawaited(_loadProvider());
                      if (_speechLoadFailed) unawaited(_loadSpeechProvider());
                    },
                    child: const Text('重试读取本机凭据'),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: _saving ? null : () => Navigator.of(context).pop(), child: const Text('取消')),
          FilledButton(onPressed: saveDisabled ? null : () => unawaited(_save()), child: Text(_saving ? '保存中…' : '保存')),
        ],
      ),
    );
  }
}
