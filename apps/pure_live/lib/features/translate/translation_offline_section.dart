import 'dart:async';

import 'package:flutter/services.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/translate/translation_offline_guides.dart';
import 'package:pure_live/platform/offline_translate.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_offline_controller.dart';

/// All-8-Client (Android Phone/Tablet/TV, iPhone, iPad, macOS, Windows, Linux) tiered
/// offline & local-host model management with strict ASR vs MT separation and pros/cons.
class TranslationOfflineSection extends StatefulWidget {
  /// Creates offline model management for the current host.
  const new({required this.host, this.isTelevision = false, super.key});

  /// Host exposing the native bridge and model pack coordinator.
  final TranslationHost host;

  /// Whether the app is currently running in TV / Android TV UI mode.
  final bool isTelevision;

  @override
  State<TranslationOfflineSection> createState() => _TranslationOfflineSectionState();
}

class _TranslationOfflineSectionState extends State<TranslationOfflineSection> {
  final Set<String> _busy = {};
  final Map<String, String> _failures = {};
  String? _operationError;
  bool _refreshing = false;
  OfflineClientFormFactor? _selectedClient;
  OfflinePerformanceTier? _selectedTier;

  @override
  void initState() {
    super.initState();
    unawaited(widget.host.offline.refresh());
  }

  static String _size(int bytes) {
    if (bytes >= 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(0)} MB';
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

  Future<void> _copyCommand(String cmd, String label) async {
    await Clipboard.setData(ClipboardData(text: cmd));
    AppNavigator.toast('已复制 $label 命令');
  }

  Future<void> _applyLocalDesktopPreset({
    required bool ollama,
    bool sevenBillion = false,
    bool thirtyBillion = false,
  }) async {
    final host = widget.host;
    final preset = ollama ? OpenAiProviderPreset.ollama : OpenAiProviderPreset.llamaServer;
    final String model;
    final String tierLabel;
    if (thirtyBillion) {
      model = ollama ? 'hf.co/tencent/Hy-MT3-30B-A3B-GGUF:Q4_K_M' : 'Hy-MT3-30B-A3B-Q4_K_M';
      tierLabel = 'Hy-MT3 30B-A3B MoE';
    } else if (sevenBillion) {
      model = ollama ? 'hf.co/tencent/Hy-MT3-7B-GGUF:Q4_K_M' : 'Hy-MT3-7B-Q4_K_M';
      tierLabel = 'Hy-MT3 7B 旗舰';
    } else {
      model = ollama ? 'hf.co/tencent/Hy-MT3-1.8B-GGUF:Q4_K_M' : 'Hy-MT3-1.8B-Q4_K_M';
      tierLabel = 'Hy-MT3 1.8B 轻量';
    }
    final nextSelection = host.cloudSelection.copyWith(textPreset: preset, textModel: model, useDeepL: false);
    await host.saveCloudConfig(selection: nextSelection, apiKey: '');
    await host.updatePreferences(host.preferences.copyWith(mode: TranslationMode.cloudByok));
    AppNavigator.toast('已切换至${preset.displayName} · $tierLabel（${preset.defaultBaseUrl}）');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.host,
    builder: (context, _) {
      final offline = widget.host.offline;
      final shortestSide = MediaQuery.sizeOf(context).shortestSide;
      final detectedClient = offline.detectClientFormFactor(
        isTelevision: widget.isTelevision,
        shortestSideLogicalPx: shortestSide,
      );
      final activeClient = _selectedClient ?? detectedClient;
      final recommendedTier = offline.recommendedTierFor(activeClient);
      final activeTier = _selectedTier ?? recommendedTier;
      final clientTiers = activeClient.tiers;
      final activeTierRec = clientTiers.firstWhere((t) => t.tier == activeTier, orElse: () => clientTiers[1]);
      final message = _operationError ?? offline.statusMessage;
      final curatedAsr = activeClient.isDesktop
          ? OfflineModelCatalog.curatedDesktopAsrModels
          : OfflineModelCatalog.curatedMobileAsrModels;
      final tinyAsrIds = {for (final m in TinyAsrModelCatalog.tinyAsrManifests) m.modelId};
      final coreAsr = curatedAsr.where((m) => !tinyAsrIds.contains(m.modelId)).toList(growable: false);
      final tinyAsrInstalledCount = TinyAsrModelCatalog.tinyAsrManifests
          .where((m) => offline.packStatuses[m.modelId]?.state == OfflinePackInstallState.installed)
          .length;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ---------------------------------------------------------------
          // 02A · All-8-Client Hardware Detection + 3-Tier Recommendation
          // ---------------------------------------------------------------
          SettingsGroup(
            title: '02A · 全平台设备分级与一键推荐（手机 / 平板 / 苹果 / 电视 / 电脑）',
            children: [
              _deviceHardwareBanner(context, offline, detectedClient, offline.recommendedTierFor(detectedClient)),
              _clientFormFactorStrip(context, detectedClient: detectedClient, activeClient: activeClient),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
                child: LiveSlidingSegmentBar<OfflinePerformanceTier>(
                  key: const ValueKey('offline-tier-selector'),
                  selected: activeTier,
                  options: [
                    LiveSegmentOption(
                      value: OfflinePerformanceTier.lowEnd,
                      label: clientTiers[0].label,
                      key: const ValueKey('offline-tier-lowEnd'),
                    ),
                    LiveSegmentOption(
                      value: OfflinePerformanceTier.midRange,
                      label: clientTiers[1].label,
                      key: const ValueKey('offline-tier-midRange'),
                    ),
                    LiveSegmentOption(
                      value: OfflinePerformanceTier.flagship,
                      label: clientTiers[2].label,
                      key: const ValueKey('offline-tier-flagship'),
                    ),
                  ],
                  onChanged: (tier) => setState(() => _selectedTier = tier),
                ),
              ),
              _tierDetailCard(
                context,
                activeClient: activeClient,
                rec: activeTierRec,
                isCurrentDeviceAndRecommended: activeClient == detectedClient && activeTier == recommendedTier,
              ),
              SwitchListTile(
                title: const Text('使用国内加速镜像（魔搭 ModelScope / hf-mirror.com）'),
                subtitle: const Text('混元模型经魔搭国内直连下载，所有模型均经官方 SHA-256 强校验'),
                value: offline.useChinaMirror,
                onChanged: (value) => offline.setUseChinaMirror(enabled: value),
              ),
              if (message != null) _notice(context, message, error: _operationError != null || offline.statusIsError),
            ],
          ),

          // ---------------------------------------------------------------
          // 02B · Category 1 — Speech Recognition, TinyLID & Punctuation Models
          // ---------------------------------------------------------------
          SettingsGroup(
            title: activeClient.isDesktop
                ? '02B · 语音听写、语种路由与标点（桌面核心 ${coreAsr.length} 款 + 11 款 TinyASR 专项包 · 自动切换）'
                : '02B · 语音听写、语种路由与标点（核心 ${coreAsr.length} 款 + 11 款 TinyASR 专项包 · 自动切换）',
            children: [
              _categoryRoleHeader(
                context,
                icon: AppIcons.audioOnly,
                title: '负责“听懂主播说的话”并转成原文（非翻译模型 · 已按语言自动路由）',
                subtitle: '中文默认启用 X-ASR 480ms 真流式（保留 Paraformer 备用）；轻量英文首选 Peel Listen 1 (44/68 MB · 热词增强)；多语种支持 SenseVoice、桌面 Parakeet v3 及下方 31–40 MB TinyASR 专项语种包 + 3.7 MB TinyLID 自动路由。',
              ),
              if (activeClient == OfflineClientFormFactor.androidTv || activeClient == OfflineClientFormFactor.iosPhone)
                _notice(
                  context,
                  activeClient == OfflineClientFormFactor.androidTv
                      ? '电视端提示：2–4 GB 普通电视盒请勿下载 631 MB Nemotron 模型；优先使用局域网电脑主机或云端模式，6 GB+ 高配盒子可装 Peel 46MB / Parakeet 110M / TinyASR。'
                      : 'iPhone 提示：受 iOS 系统单进程内存限制，仅建议轻量 Peel 46MB / Parakeet 110M 或 SenseVoice，请勿在 iPhone 上加载 631 MB 大语音包。',
                ),
              for (final model in coreAsr)
                _curatedModelCard(context, model, recommendedIds: activeTierRec.recommendedModelIds),
              for (final model in OfflineModelCatalog.runnableLanguageIdModels)
                _curatedModelCard(context, model, recommendedIds: activeTierRec.recommendedModelIds),
              ExpansionTile(
                key: const ValueKey('offline-tinyasr-expansion'),
                leading: Icon(AppIcons.settingsLanguage, color: Theme.of(context).colorScheme.primary),
                title: Text('TinyASR v10 轻量化专项语种包（11 包 · 30–38 MB · 已装 $tinyAsrInstalledCount/11）'),
                subtitle: const Text('日/韩/粤/西/意/葡/法/德/俄/乌/泰/越/阿/印尼/印地 · 原生 Rust 内核 · 55–133× 实时 · Apache-2.0'),
                children: [
                  for (final model in TinyAsrModelCatalog.tinyAsrManifests)
                    _curatedModelCard(context, model, recommendedIds: activeTierRec.recommendedModelIds),
                ],
              ),
              for (final model in OfflineModelCatalog.runnablePunctuationModels)
                _curatedModelCard(context, model, recommendedIds: activeTierRec.recommendedModelIds),
              if (offline.retiredLegacyBytes > 0) _retiredLegacyCleanupBanner(context, offline),
              _storageAndGuardrailFooter(context, offline),
            ],
          ),

          // ---------------------------------------------------------------
          // 02C · Category 2 — Text Translation Models (MT ONLY)
          // ---------------------------------------------------------------
          SettingsGroup(
            title: '02C · 文本翻译模型（把原文与弹幕 → 翻成中文 · 与语音严格分离）',
            children: [
              _categoryRoleHeader(
                context,
                icon: AppIcons.settingsLanguage,
                title: '负责“把原文字幕与弹幕翻译成目标语言”',
                subtitle: '与上方语音听写模型各司其职。Android 手机/平板与 Windows/Linux 电脑可直接内置运行 Hy-MT3 1.8B（Apache-2.0 · 102 语种）；iPhone/iPad/macOS 原生支持 Apple 系统离线翻译；电脑主机可经内置 Companion 或 llama-server --jinja 跑 Hy-MT3 7B / 30B-A3B 并共享全屋！',
              ),
              if (activeClient.supportsMlKit)
                _mlKitTierCard(context, offline, activeClient: activeClient, activeTier: activeTier),
              if (activeClient.supportsAppleNativeMt) _appleNativeTranslationCard(context, activeClient),
              if (activeClient.supportsEmbeddedGguf) ...[
                if (activeClient == OfflineClientFormFactor.macos)
                  _notice(
                    context,
                    'macOS 提示：如安装包未附带 libpurelive_llama.dylib，系统离线模式将自动路由至 Apple 系统离线翻译或下方本机 llama-server / Ollama。',
                  ),
                for (final model in OfflineModelCatalog.runnableTextModels)
                  _curatedModelCard(context, model, recommendedIds: activeTierRec.recommendedModelIds),
              ],
              if (!activeClient.supportsMlKit && !activeClient.supportsAppleNativeMt && !activeClient.isDesktop)
                _appleOrTvQuickSwitchCard(context, activeClient),
              if (activeClient.isDesktop)
                _desktopPowerhouseCard(context, activeClient)
              else
                ExpansionTile(
                  key: const ValueKey('offline-desktop-powerhouse-expansion'),
                  leading: Icon(AppIcons.castDevice, color: Theme.of(context).colorScheme.primary),
                  title: const Text('Windows / macOS / Linux 电脑旗舰算力（Hy-MT3 7B / 30B-A3B · 局域网共享）'),
                  subtitle: const Text('家里电脑跑 7B / 30B-A3B MoE 模型，Android / iPhone / iPad / 电视零费用接入'),
                  children: [_desktopPowerhouseCard(context, OfflineClientFormFactor.windows)],
                ),
            ],
          ),
        ],
      );
    },
  );

  Widget _deviceHardwareBanner(
    BuildContext context,
    TranslationOfflineController offline,
    OfflineClientFormFactor detectedClient,
    OfflinePerformanceTier recommendedTier,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final ramBytes = offline.detectedTotalRamBytes;
    final ramText = ramBytes > 0 ? '${(ramBytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB 内存' : '硬件自检中';
    final gpuText = offline.detectedGpuHint.isNotEmpty ? ' · ${offline.detectedGpuHint}' : '';
    final matchedTier = detectedClient.tiers.firstWhere(
      (t) => t.tier == recommendedTier,
      orElse: () => detectedClient.tiers[1],
    );
    final title = detectedClient.isDesktop
        ? '本机已识别：${detectedClient.label} · ${offline.detectedCpuCores} 核 · $ramText$gpuText'
        : '本机已识别：${detectedClient.label} · $ramText → 推荐「${matchedTier.label}」';
    return ListTile(
      key: const ValueKey('offline-device-hardware-banner'),
      leading: Icon(
        detectedClient.isDesktop || detectedClient == OfflineClientFormFactor.androidTv
            ? AppIcons.castDevice
            : AppIcons.settingsHardwareDecoding,
        color: scheme.primary,
      ),
      title: Text(title, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
      subtitle: const Text('已覆盖全部 8 类客户端；可点击下方设备标签查看任意终端（含 Linux/macOS/Windows/iPhone/iPad/平板/电视）的三档优缺点。'),
      trailing: IconButton(
        tooltip: '刷新设备与模型状态',
        onPressed: _refreshing ? null : () => unawaited(_refresh()),
        icon: _refreshing
            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(AppIcons.refresh),
      ),
    );
  }

  Widget _clientFormFactorStrip(
    BuildContext context, {
    required OfflineClientFormFactor detectedClient,
    required OfflineClientFormFactor activeClient,
  }) => SizedBox(
    height: 40,
    child: ListView(
      key: const ValueKey('offline-client-formfactor-strip'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      children: [
        for (final client in OfflineClientFormFactor.values)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ChoiceChip(
              key: ValueKey('offline-client-${client.name}'),
              visualDensity: VisualDensity.compact,
              label: Text(client == detectedClient ? '${client.label}（本机）' : client.label),
              selected: activeClient == client,
              onSelected: (_) => setState(() {
                _selectedClient = client;
                _selectedTier = null;
              }),
            ),
          ),
      ],
    ),
  );

  Widget _tierDetailCard(
    BuildContext context, {
    required OfflineClientFormFactor activeClient,
    required ClientTierRecommendation rec,
    required bool isCurrentDeviceAndRecommended,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = LiveColorTokens.of(context);
    return Container(
      key: ValueKey('offline-tier-card-${activeClient.name}-${rec.tier.name}'),
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isCurrentDeviceAndRecommended
              ? scheme.primary.withValues(alpha: 0.65)
              : scheme.outlineVariant.withValues(alpha: 0.55),
          width: isCurrentDeviceAndRecommended ? 1.4 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${activeClient.label} · ${rec.label}',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              if (isCurrentDeviceAndRecommended)
                DecoratedBox(
                  decoration: BoxDecoration(color: tokens.brandSoft, borderRadius: BorderRadius.circular(6)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Text(
                      '最匹配本机',
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(color: tokens.brand, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
            ],
          ),
          Text(
            '适用硬件：${rec.deviceSpec}',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          Text('推荐听写：${rec.asrSummary}', style: Theme.of(context).textTheme.bodySmall),
          Text('推荐翻译：${rec.mtSummary}', style: Theme.of(context).textTheme.bodySmall),
          Text(
            '表现参考：${rec.measuredSpeed} · ${rec.measuredRam}',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: scheme.primary, fontFeatures: const [FontFeature.tabularFigures()]),
          ),
          const Divider(height: 10),
          for (final p in rec.pros)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(AppIcons.selected, size: 14, color: tokens.success),
                const SizedBox(width: 6),
                Expanded(child: Text('优点：$p', style: Theme.of(context).textTheme.bodySmall)),
              ],
            ),
          for (final c in rec.cons)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(AppIcons.about, size: 14, color: scheme.onSurfaceVariant),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '局限：$c',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          if (rec.preferCloudOrCompanion) ...[
            const SizedBox(height: 2),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton.tonal(
                  onPressed: () => unawaited(
                    widget.host.updatePreferences(widget.host.preferences.copyWith(mode: TranslationMode.companion)),
                  ),
                  child: const Text('切到「局域网主机」白嫖电脑 7B'),
                ),
                OutlinedButton(
                  onPressed: () => unawaited(
                    widget.host.updatePreferences(widget.host.preferences.copyWith(mode: TranslationMode.cloudByok)),
                  ),
                  child: const Text('切到「云端 API」零本地负担'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _appleNativeTranslationCard(BuildContext context, OfflineClientFormFactor client) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = LiveColorTokens.of(context);
    final osReq = client == OfflineClientFormFactor.macos ? 'macOS 15+' : 'iOS / iPadOS 18+';
    return Container(
      key: const ValueKey('offline-apple-mt-card'),
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Apple 系统原生离线翻译（${client.label} · $osReq）',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(color: tokens.brandSoft, borderRadius: BorderRadius.circular(6)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Text(
                    '零包体原生加速',
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: tokens.brand, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
          Text(
            '自动调用 Apple Translation 框架在设备端离线翻译，无需额外打包模型体积，并避开 iOS 内存强杀；首次使用请在系统「设置 → 通用 → 语言与地区 → 翻译语言」预先下载所需语言包。也可随时切到云端 API 或局域网电脑主机。',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, height: 1.4),
          ),
        ],
      ),
    );
  }

  Widget _appleOrTvQuickSwitchCard(BuildContext context, OfflineClientFormFactor client) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Text(
            '${client.label} 文本翻译引擎说明',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
          ),
          Text(
            'Android 专有 ML Kit 与嵌入式混元 JNI 仅运行于 Android 设备。${client.label} 推荐使用上方「云端 API（OpenCode Go DeepSeek 1214 极速）」或「局域网主机（连接家里 Mac / Windows / Linux 电脑跑混元 7B）」获得零发热、防系统杀后台的最佳体验。',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, height: 1.4),
          ),
        ],
      ),
    );
  }

  Widget _categoryRoleHeader(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          Icon(icon, size: 18, color: scheme.primary),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(title, style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, height: 1.35),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _mlKitTierCard(
    BuildContext context,
    TranslationOfflineController offline, {
    required OfflineClientFormFactor activeClient,
    required OfflinePerformanceTier activeTier,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = LiveColorTokens.of(context);
    final isLowPrimary =
        activeTier == OfflinePerformanceTier.lowEnd || activeClient == OfflineClientFormFactor.androidTv;
    final installedCount = offline.installedLanguages.length;
    return Container(
      key: const ValueKey('offline-mt-mlkit-card'),
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isLowPrimary ? scheme.primary.withValues(alpha: 0.65) : scheme.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'ML Kit 轻量离线神经翻译（Android 手机 / 平板 / 高配电视盒）',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: isLowPrimary ? tokens.brandSoft : scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        child: Text(
                          isLowPrimary ? '当前档位首选' : '弹幕/预览瞬译底座',
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: isLowPrimary ? tokens.brand : scheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                Text(
                  '约 30 MB/语种 · 15–30 ms 瞬译 · 已装 $installedCount 个语言包',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.primary),
                ),
                Text(
                  '优点：体积极小、零发热、弹幕刷屏瞬出不卡顿。\n'
                  '缺点：直译感偏强，不理解复杂上下文与游戏梗；下载语言包需连通 Google 服务。',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, height: 1.38),
                ),
              ],
            ),
          ),
          if (!offline.nativeSupported)
            _notice(context, '当前非 Android 设备：ML Kit 语言包仅在 Android 手机/平板/高配电视盒运行。')
          else ...[
            for (final pack in OfflineTranslateBridge.supportedPacks.take(4)) _languageRow(context, pack),
            ExpansionTile(
              title: const Text('展开更多语种包（西 / 法 / 德 / 俄 / 泰 / 越 / 印尼）'),
              children: [for (final pack in OfflineTranslateBridge.supportedPacks.skip(4)) _languageRow(context, pack)],
            ),
          ],
        ],
      ),
    );
  }

  Widget _desktopPowerhouseCard(BuildContext context, OfflineClientFormFactor desktopClient) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = LiveColorTokens.of(context);
    final cmds = desktopHyMtCommandsForClient(desktopClient);
    const companionModels = OfflineModelCatalog.desktopCompanionTextModels;
    return Container(
      key: const ValueKey('offline-desktop-hymt-7b-card'),
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '腾讯混元 Hy-MT3 7B / 30B-A3B（${desktopClient.label} 本地与全屋共享主机）',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(color: tokens.brandSoft, borderRadius: BorderRadius.circular(6)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Text(
                    '102 语旗舰',
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: tokens.brand, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
          Text(cmds.accelNote, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.primary)),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final m in companionModels)
                DecoratedBox(
                  key: ValueKey('offline-companion-gate-${m.modelId}'),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest.withValues(alpha: 0.8),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Text(
                      '${m.displayName} · ${_size(m.downloadBytes)}'
                      '${m.minimumVramBytes > 0 ? ' · VRAM ≥${(m.minimumVramBytes / (1024 * 1024 * 1024)).round()}G' : ''}'
                      ' · RAM ≥${(m.minimumRamBytes / (1024 * 1024 * 1024)).round()}G',
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()], fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
            ],
          ),
          Text(
            '优点：Hy-MT3 7B Q4_K_M (4.79 GB) 与 30B-A3B MoE Q4_K_M (18.16 GB，仅激活 3B) 覆盖 102 语种，Apache-2.0 免费断网，并可局域网共享给全屋 Android / iPhone / iPad / 电视。\n'
            '注意：7B 与 30B-A3B 须带 `--jinja` 启动 llama-server 以启用官方聊天模板与非思考模式；核显/8G 笔记本可直接使用上方内置 Hy-MT3 1.8B。',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, height: 1.4),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(8),
            ),
            child: SelectableText(
              'Ollama 7B：${cmds.ollama7b}\n'
              'llama-server 7B：${cmds.llamaServer7b}\n'
              'llama-server 30B-A3B：${cmds.llamaServer30b}\n'
              '全屋共享：${cmds.lanShare}',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(fontFamily: 'monospace', height: 1.45),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              FilledButton.tonalIcon(
                key: const ValueKey('desktop-preset-ollama-7b'),
                onPressed: () => unawaited(_applyLocalDesktopPreset(ollama: true, sevenBillion: true)),
                icon: const Icon(AppIcons.settingsHardwareDecoding, size: 16),
                label: const Text('一键接入 Ollama 7B'),
              ),
              OutlinedButton.icon(
                key: const ValueKey('desktop-preset-llamaserver-7b'),
                onPressed: () => unawaited(_applyLocalDesktopPreset(ollama: false, sevenBillion: true)),
                icon: const Icon(AppIcons.lanAddress, size: 16),
                label: const Text('一键接入 llama-server 7B'),
              ),
              OutlinedButton(
                key: const ValueKey('desktop-preset-llamaserver-30b'),
                onPressed: () => unawaited(_applyLocalDesktopPreset(ollama: false, thirtyBillion: true)),
                child: const Text('工作站接入 30B-A3B'),
              ),
              OutlinedButton(
                key: const ValueKey('desktop-preset-ollama-18b'),
                onPressed: () => unawaited(_applyLocalDesktopPreset(ollama: true)),
                child: const Text('轻薄本/8G 用 1.8B'),
              ),
              TextButton.icon(
                onPressed: () => unawaited(_copyCommand(cmds.lanShare, '局域网全屋共享主机')),
                icon: const Icon(AppIcons.copy, size: 16),
                label: const Text('复制全屋共享命令'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _languageRow(BuildContext context, OfflineLanguagePack pack) {
    final offline = widget.host.offline;
    final installed = pack.builtin || offline.installedLanguages.contains(pack.code);
    final downloading = !pack.builtin && offline.downloadingLanguages.contains(pack.code);
    final busy = _busy.contains('language-${pack.code}');
    final tokens = LiveColorTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        spacing: 10,
        children: [
          Expanded(child: Text(pack.label, style: Theme.of(context).textTheme.bodyMedium)),
          if (pack.builtin)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: tokens.success.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text('内置就绪', style: Theme.of(context).textTheme.labelMedium?.copyWith(color: tokens.success)),
            )
          else if (downloading) ...[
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

  Widget _curatedModelCard(BuildContext context, OfflineModelManifest model, {required List<String> recommendedIds}) {
    final offline = widget.host.offline;
    final status = offline.packStatuses[model.modelId];
    final state = status?.state ?? OfflinePackInstallState.notInstalled;
    final downloading = state == OfflinePackInstallState.downloading;
    final installed = state == OfflinePackInstallState.installed;
    final busy = _busy.contains(model.modelId);
    final failure =
        _failures[model.modelId] ??
        (state == OfflinePackInstallState.failed ? offline.statusMessage ?? '下载失败，请重试。' : null);
    final guide = curatedOfflineModelGuides[model.modelId];
    final fitsTier = recommendedIds.contains(model.modelId);
    final scheme = Theme.of(context).colorScheme;
    final tokens = LiveColorTokens.of(context);
    final isAsrModel = model.kind == OfflineModelKind.streamingAsr;
    final isHyMtModel = model.kind == OfflineModelKind.textTranslation;
    final isPreferredAsr = isAsrModel && offline.preferredAsrModelId == model.modelId;
    final activeHyMtId = offline.resolveInstalledHyMtModelId();
    final isCurrentlyActiveHyMt = isHyMtModel && activeHyMtId == model.modelId;
    final isPreferredHyMt = isHyMtModel && offline.preferredHyMtModelId == model.modelId;
    final effectiveAsrLang = widget.host.activeEffectiveAsrLanguage;
    final activeAsrBundle = isAsrModel ? offline.resolveInstalledAsrBundle(sourceLanguage: effectiveAsrLang) : null;
    final isCurrentlyActiveAsr = isAsrModel && activeAsrBundle?.modelId == model.modelId;

    return Container(
      key: ValueKey('offline-model-${model.modelId}'),
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: installed
              ? tokens.success.withValues(alpha: 0.55)
              : fitsTier
              ? scheme.primary.withValues(alpha: 0.55)
              : scheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Row(
            spacing: 8,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                model.kind == OfflineModelKind.streamingAsr ||
                        model.kind == OfflineModelKind.punctuation ||
                        model.kind == OfflineModelKind.languageIdentification
                    ? AppIcons.audioOnly
                    : AppIcons.settingsLanguage,
                size: 19,
                color: installed ? tokens.success : scheme.primary,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            model.displayName,
                            style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                        if (guide != null)
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: installed
                                  ? tokens.success.withValues(alpha: 0.14)
                                  : fitsTier
                                  ? tokens.brandSoft
                                  : scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              child: Text(
                                installed ? '已就绪' : (fitsTier ? '当前档推荐' : guide.badge),
                                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                  color: installed
                                      ? tokens.success
                                      : fitsTier
                                      ? tokens.brand
                                      : scheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    Text(
                      guide?.measuredStats ??
                          '${_size(model.downloadBytes)} · RAM 约 ${_size(model.estimatedMemoryBytes)} · ${model.license}',
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: scheme.primary, fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (guide != null) ...[
            Text(
              '作用：${guide.roleSummary}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurface),
            ),
            Text(
              '优点：${guide.pros}\n缺点：${guide.cons}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, height: 1.38),
            ),
          ],
          if (installed)
            Text(
              '本机已校验安装 · 占用 ${_size(status!.totalBytes)} · 协议 ${model.license}',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(color: tokens.success),
            ),
          if (installed && isHyMtModel && (isCurrentlyActiveHyMt || !offline.hyMtEnabled))
            SwitchListTile(
              key: ValueKey(
                model.modelId == OfflineModelCatalog.hyMt3_18bQ4Km.modelId
                    ? 'offline-hymt-toggle'
                    : 'offline-hymt-toggle-${model.modelId}',
              ),
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(
                '启用本地混元 1.8B 精译',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                offline.hyMtEnabled ? '已开启：优先使用本模型精译主播语音与 SC（关闭可切回轻量引擎省电）' : '已关闭：当前不加载 1.8B 内存（模型文件保留在本地）',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              value: offline.hyMtEnabled,
              onChanged: (value) => unawaited(widget.host.setHyMtEnabled(enabled: value)),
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
                  ? Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      alignment: WrapAlignment.end,
                      children: [
                        if (isAsrModel && isPreferredAsr)
                          FilledButton.tonalIcon(
                            key: ValueKey('offline-prefer-${model.modelId}'),
                            onPressed: busy ? null : () => unawaited(widget.host.setPreferredAsrModelId('')),
                            icon: const Icon(AppIcons.selected, size: 16),
                            label: const Text('当前首选（点此恢复自动）'),
                          )
                        else if (isAsrModel)
                          OutlinedButton(
                            key: ValueKey('offline-prefer-${model.modelId}'),
                            onPressed: busy ? null : () => unawaited(widget.host.setPreferredAsrModelId(model.modelId)),
                            child: Text(isCurrentlyActiveAsr ? '自动生效 · 固定首选' : '设为首选'),
                          ),
                        if (isHyMtModel && isPreferredHyMt)
                          FilledButton.tonalIcon(
                            key: ValueKey('offline-prefer-mt-${model.modelId}'),
                            onPressed: busy ? null : () => unawaited(widget.host.setPreferredHyMtModelId('')),
                            icon: const Icon(AppIcons.selected, size: 16),
                            label: const Text('当前锁定（点此恢复默认 Hy-MT3）'),
                          )
                        else if (isHyMtModel)
                          OutlinedButton(
                            key: ValueKey('offline-prefer-mt-${model.modelId}'),
                            onPressed: busy
                                ? null
                                : () => unawaited(widget.host.setPreferredHyMtModelId(model.modelId)),
                            child: Text(isCurrentlyActiveHyMt ? '当前生效 · 设为固定首选' : '一键切换使用此版本'),
                          ),
                        TextButton.icon(
                          onPressed: busy
                              ? null
                              : () => unawaited(
                                  _run(model.modelId, () async {
                                    if (isPreferredAsr) await widget.host.setPreferredAsrModelId('');
                                    if (isPreferredHyMt) await widget.host.setPreferredHyMtModelId('');
                                    await offline.deletePack(model.modelId);
                                  }),
                                ),
                          icon: const Icon(AppIcons.delete, size: 17),
                          label: const Text('卸载释放空间'),
                        ),
                      ],
                    )
                  : FilledButton.tonalIcon(
                      onPressed: busy ? null : () => unawaited(_run(model.modelId, () => offline.downloadPack(model))),
                      icon: const Icon(AppIcons.download, size: 17),
                      label: Text(
                        busy
                            ? '处理中…'
                            : failure == null
                            ? '下载 (${_size(model.downloadBytes)})'
                            : '重试下载',
                      ),
                    ),
            ),
        ],
      ),
    );
  }

  Widget _retiredLegacyCleanupBanner(BuildContext context, TranslationOfflineController offline) {
    final scheme = Theme.of(context).colorScheme;
    final busy = _busy.contains('clear-retired');
    return Container(
      key: const ValueKey('offline-retired-legacy-cleanup-card'),
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Row(
            spacing: 8,
            children: [
              Icon(AppIcons.delete, size: 18, color: scheme.primary),
              Expanded(
                child: Text(
                  '检测到旧版淘汰模型残留（${_size(offline.retiredLegacyBytes)}）',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          Text(
            '旧版受地域许可限制的 HY-MT1.5 模型、川渝方言 Paraformer 与早期 Zipformer 模型已淘汰下线，可一键安全释放空间，不影响当前已安装模型。',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, height: 1.35),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.tonalIcon(
              key: const ValueKey('offline-clear-retired-btn'),
              onPressed: busy ? null : () => unawaited(_run('clear-retired', offline.clearRetiredLegacyModels)),
              icon: const Icon(AppIcons.delete, size: 17),
              label: Text(busy ? '清理中…' : '一键清理释放空间'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _storageAndGuardrailFooter(BuildContext context, TranslationOfflineController offline) {
    final sourceLang = widget.host.activeEffectiveAsrLanguage;
    final diskBytes = offline.packDiskBytes;
    final ramBytes = offline.estimatedRunningRamBytesFor(
      sourceLanguage: sourceLang,
      includeHyMt: widget.host.isHyMtActive || offline.hasInstalledHyMtModel,
    );
    final bundle = offline.resolveInstalledAsrBundle(sourceLanguage: sourceLang);
    final hasPunct = offline.hasInstalledPunctuationModel;
    final langLabel = switch (sourceLang) {
      'zh' => '中文普通话',
      'yue' => '粤语',
      'en' => '英文',
      'ja' => '日语',
      'ko' => '韩语',
      'es' => '西班牙语',
      'fr' => '法语',
      'de' => '德语',
      'ru' => '俄语',
      'th' => '泰语',
      'vi' => '越南语',
      'id' => '印尼语',
      'ar' => '阿拉伯语',
      'hi' => '印地语',
      _ => '多语自动',
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '离线模型总占 ${_size(diskBytes)} · 活跃听写内存约 ${(ramBytes / (1024 * 1024)).round()} MB',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(fontWeight: FontWeight.w600, fontFeatures: const [FontFeature.tabularFigures()]),
                ),
              ),
              TextButton(
                key: const ValueKey('offline-clear-cache-btn'),
                onPressed: () => unawaited(offline.clearTempCache()),
                child: const Text('清理临时缓存'),
              ),
            ],
          ),
          Text(
            bundle != null
                ? '当前首选听写模型（$langLabel）：${bundle.modelId}${offline.preferredAsrModelId == bundle.modelId ? '（手动首选）' : '（自动优选）'}${hasPunct ? ' · 中文标点：已启用' : ''}${offline.resolveInstalledTinyLidPath() != null ? ' · TinyLID：已启用' : ''} · 文本精译：${offline.hasInstalledHyMtModel ? 'Hy-MT3 1.8B' : '轻量引擎'}'
                : '护栏保护：移动端严格 ≤ ${OfflineGuardrailSpec.maxSharedThreads} 线程 · 持续过载自动降级 · 绝不偷偷切换付费云端 API。',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: bundle != null
                  ? Theme.of(context).colorScheme.primary
                  : Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _notice(BuildContext context, String text, {bool error = false}) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: error ? scheme.errorContainer : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: error ? scheme.onErrorContainer : scheme.onSurfaceVariant),
      ),
    );
  }
}
