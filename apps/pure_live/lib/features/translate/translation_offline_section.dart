import 'dart:async';

import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/platform/offline_translate.dart';
import 'package:pure_live/shared/translate/translation_host.dart';

/// Real native language packs and verified open-source model downloads.
class TranslationOfflineSection extends StatefulWidget {
  /// Creates offline model management for the current host.
  const new({required this.host, super.key});

  /// Host exposing the native bridge and model pack coordinator.
  final TranslationHost host;

  @override
  State<TranslationOfflineSection> createState() => _TranslationOfflineSectionState();
}

class _TranslationOfflineSectionState extends State<TranslationOfflineSection> {
  final Set<String> _busy = {};
  final Map<String, String> _failures = {};
  String? _operationError;
  bool _refreshing = false;

  static String _size(int bytes) {
    if (bytes >= 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _run(String id, Future<void> Function() action) async {
    if (_busy.contains(id)) return;
    setState(() {
      _busy.add(id);
      _failures.remove(id);
      _operationError = null;
    });
    try {
      await action();
      final offline = widget.host.offline;
      if (offline.statusIsError && offline.statusMessage != null) {
        _failures[id] = offline.statusMessage!;
      }
    } on Object catch (error) {
      final clean = TranslationSyncIsolation.redactDiagnostic(error.toString());
      _failures[id] = clean;
      _operationError = clean;
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    await _run('refresh', widget.host.offline.refresh);
    if (mounted) setState(() => _refreshing = false);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.host,
    builder: (context, _) {
      final offline = widget.host.offline;
      final message = _operationError ?? offline.statusMessage;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsGroup(
            title: '02 · 本机离线引擎',
            children: [
              ListTile(
                leading: const Icon(AppIcons.settingsLanguage),
                title: const Text('本机离线神经翻译'),
                subtitle: const Text('零 API Key · 断网可用 · 15-40 ms\n首次使用请下载目标语种与直播源语种。'),
                isThreeLine: true,
                trailing: IconButton(
                  tooltip: '刷新语言包与模型状态',
                  onPressed: _refreshing ? null : () => unawaited(_refresh()),
                  icon: _refreshing
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(AppIcons.refresh),
                ),
              ),
              if (message != null) _notice(context, message, error: _operationError != null || offline.statusIsError),
              if (!offline.nativeSupported) _notice(context, 'Android 支持本机神经翻译；桌面端请使用本机 llama-server / Ollama 或局域网主机。'),
              for (final pack in OfflineTranslateBridge.supportedPacks.take(4)) _languageRow(context, pack),
              ExpansionTile(
                title: const Text('更多语种（西/法/德/俄/泰/越/印尼）'),
                children: [
                  for (final pack in OfflineTranslateBridge.supportedPacks.skip(4)) _languageRow(context, pack),
                ],
              ),
            ],
          ),
          SettingsGroup(
            title: '开源 VAD / ASR / MT 模型包',
            children: [
              SwitchListTile(
                title: const Text('使用国内加速镜像 (hf-mirror.com)'),
                subtitle: const Text('用于后续下载；下载完成后校验文件完整性'),
                value: offline.useChinaMirror,
                onChanged: (value) => offline.setUseChinaMirror(enabled: value),
              ),
              for (final model in [
                OfflineModelCatalog.streamingZipformerEn20m,
                ...OfflineModelCatalog.pureLiveAiModels.where(
                  (m) => m.modelId != OfflineModelCatalog.streamingZipformerEn20m.modelId,
                ),
              ])
                _modelRow(context, model),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '模型总占用 ${_size(offline.packDiskBytes)} · 预计内存 ${(offline.estimatedRunningRamBytes / (1024 * 1024)).round()} / 400 MB',
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                        TextButton(
                          key: const ValueKey('offline-clear-cache-btn'),
                          onPressed: () => unawaited(offline.clearTempCache()),
                          child: const Text('清理临时缓存'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        minHeight: 5,
                        value: (offline.estimatedRunningRamBytes / (400 * 1024 * 1024)).clamp(0.0, 1.0),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      offline.hasInstalledAsrBundle
                          ? '端侧流式语音已就绪（${offline.resolveInstalledAsrBundle()!.modelId}）：Twitch / 虎牙等直播间可直接 100% 离线听声出双语字幕'
                          : '提示：下载上方「Streaming Zipformer EN 20M」后，即可在 Twitch 直播间 100% 离线听主播说话实时出双语字幕',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: offline.hasInstalledAsrBundle
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              _notice(
                context,
                '只读护栏 · <= ${OfflineGuardrailSpec.maxSharedThreads} 线程 · 400/500 MB 护栏 · 绝不偷切付费云端\n'
                'ARM64 · 至少 6 GB RAM · 持续 RTF > ${OfflineGuardrailSpec.maxSustainedRtf} 时降级。开源包按需储存，安装状态与实时引擎状态分别显示。',
              ),
            ],
          ),
        ],
      );
    },
  );

  Widget _languageRow(BuildContext context, OfflineLanguagePack pack) {
    final offline = widget.host.offline;
    final installed = offline.installedLanguages.contains(pack.code);
    final downloading = offline.downloadingLanguages.contains(pack.code);
    final busy = _busy.contains('language-${pack.code}');
    final tokens = LiveColorTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        spacing: 10,
        children: [
          Expanded(child: Text(pack.label, style: Theme.of(context).textTheme.bodyMedium)),
          if (downloading) ...[
            const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            Text('下载中…', style: Theme.of(context).textTheme.labelMedium),
          ] else if (installed) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: tokens.success.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text('已安装', style: Theme.of(context).textTheme.labelMedium?.copyWith(color: tokens.success)),
            ),
            IconButton(
              tooltip: '删除${pack.label}语言包',
              onPressed: busy
                  ? null
                  : () => unawaited(_run('language-${pack.code}', () => offline.deleteLanguage(pack.code))),
              icon: const Icon(AppIcons.delete),
            ),
          ] else
            FilledButton.tonal(
              onPressed: busy || !offline.nativeSupported
                  ? null
                  : () => unawaited(_run('language-${pack.code}', () => offline.downloadLanguage(pack.code))),
              child: Text('下载 (~${pack.approxMb} MB)'),
            ),
        ],
      ),
    );
  }

  Widget _modelRow(BuildContext context, OfflineModelManifest model) {
    final offline = widget.host.offline;
    final status = offline.packStatuses[model.modelId];
    final state = status?.state ?? OfflinePackInstallState.notInstalled;
    final downloading = state == OfflinePackInstallState.downloading;
    final installed = state == OfflinePackInstallState.installed;
    final busy = _busy.contains(model.modelId);
    final failure =
        _failures[model.modelId] ??
        (state == OfflinePackInstallState.failed ? offline.statusMessage ?? '下载失败，请重试。' : null);
    final pal = Theme.of(context).colorScheme;
    return Padding(
      key: ValueKey('offline-model-${model.modelId}'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            spacing: 10,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                model.kind == OfflineModelKind.vad
                    ? AppIcons.roomGain
                    : model.kind == OfflineModelKind.streamingAsr
                    ? AppIcons.audioOnly
                    : AppIcons.settingsLanguage,
                size: 20,
                color: pal.primary,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(model.displayName, style: Theme.of(context).textTheme.titleSmall),
                    Text(
                      '${_size(model.downloadBytes)} · RAM 约 ${_size(model.estimatedMemoryBytes)} · ${model.license}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (installed)
                      Text('已安装 · ${_size(status!.totalBytes)}', style: Theme.of(context).textTheme.labelMedium),
                  ],
                ),
              ),
            ],
          ),
          if (failure != null) _notice(context, failure, error: true),
          if (downloading && failure == null) ...[
            LinearProgressIndicator(value: status!.progress),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('${(status.progress * 100).round()}%', style: Theme.of(context).textTheme.labelMedium),
                TextButton(onPressed: () => offline.cancelPackDownload(model.modelId), child: const Text('取消')),
              ],
            ),
          ] else
            Align(
              alignment: Alignment.centerRight,
              child: installed
                  ? TextButton.icon(
                      onPressed: busy
                          ? null
                          : () => unawaited(_run(model.modelId, () => offline.deletePack(model.modelId))),
                      icon: const Icon(AppIcons.delete, size: 18),
                      label: const Text('删除'),
                    )
                  : FilledButton.tonalIcon(
                      onPressed: busy ? null : () => unawaited(_run(model.modelId, () => offline.downloadPack(model))),
                      icon: const Icon(AppIcons.download, size: 18),
                      label: Text(
                        busy
                            ? '处理中…'
                            : failure == null
                            ? '下载'
                            : '重试下载',
                      ),
                    ),
            ),
        ],
      ),
    );
  }

  Widget _notice(BuildContext context, String text, {bool error = false}) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: error ? scheme.errorContainer : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: error ? scheme.onErrorContainer : scheme.onSurfaceVariant),
      ),
    );
  }
}
