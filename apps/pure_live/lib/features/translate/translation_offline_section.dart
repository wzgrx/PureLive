import 'dart:async';

import 'package:flutter/services.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/platform/offline_translate.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_offline_controller.dart';

/// Curated metadata explaining each model's exact role, measured speed, pros & cons
/// so users immediately know what each model does and which one fits their device.
@immutable
final class _CuratedModelGuide {
  const new({
    required this.badge,
    required this.roleSummary,
    required this.measuredStats,
    required this.pros,
    required this.cons,
  });

  final String badge;
  final String roleSummary;
  final String measuredStats;
  final String pros;
  final String cons;
}

const Map<String, _CuratedModelGuide> _modelGuides = {
  'parakeet-tdt-110m-en-int8': _CuratedModelGuide(
    badge: '轻量英文首选',
    roleSummary: '轻量英文语音听写（Twitch / 英文游戏解说）+ 内置 Silero VAD v5',
    measuredStats: '体积 130 MB · 实测 RTF 0.015 · 内存 ~175 MB',
    pros: '体积最小、速度极快不发热、抗游戏背景音效强、自带英文标点',
    cons: '仅识别英文（看日语/韩语/中文直播请安装下方多语种模型）',
  ),
  'sensevoice-small-int8-2025': _CuratedModelGuide(
    badge: '多语种一包通吃',
    roleSummary: '中 / 英 / 日 / 韩 / 粤 5 语种语音听写 + 自动标点规整 + Silero VAD v5',
    measuredStats: '体积 228 MB · 实测 RTF 0.038 · 内存 ~210 MB',
    pros: '一个模型替代旧版 4 个语音包，通吃 VTuber 日语 / 韩流 / 中文 / 粤语 / 英文',
    cons: '英文极快机关枪语速与重口音准确度略逊于 631 MB 的 Nemotron 旗舰模型',
  ),
  'nemotron-streaming-en-0.6b-int8': _CuratedModelGuide(
    badge: '旗舰英文真流式',
    roleSummary: 'O(1) 真流式英文旗舰听写（极速口播、重口音、嘈杂电竞赛事）',
    measuredStats: '体积 631 MB · 真流式 RTF 0.19 · 内存 ~340 MB',
    pros: '真正 O(1) 流式边听边出字，快语速近乎零漏词，英文准确度第一梯队',
    cons: '体积偏大、仅支持英文，中低配手机/电视/iPhone 不建议开启（防过热或杀后台）',
  ),
  'parakeet-tdt-0.6b-v3-int8': _CuratedModelGuide(
    badge: '桌面 25 语种旗舰',
    roleSummary: '欧美 25 语种超高精度听写（英/西/法/德/俄/意/葡/土等）',
    measuredStats: '体积 641 MB · 电脑端 RTF <0.08 · 内存 ~420 MB',
    pros: '欧美全语种 SOTA 识别准确度，适合 Windows / macOS / Linux 电脑看外语直播',
    cons: '体积与算力要求偏高，仅推荐 12 GB+ 内存电脑或旗舰平板使用',
  ),
  'hy-mt1.5-1.8b-q4km': _CuratedModelGuide(
    badge: 'Android 旗舰精译',
    roleSummary: '腾讯混元 1.8B 端侧神经翻译大模型（33 语种 · 上下文 + 黑话术语干预）',
    measuredStats: '体积 1.06 GB · 真机实测首字 116–127 ms · mmap 内存 ~96 MB',
    pros: '字幕组级自然译文、100% 离线免费、魔搭国内直连高速下载、单线程省电运行',
    cons: '仅限 8 GB+ Android 手机/平板内嵌运行（iOS/TV/电脑请使用对应档位方案）',
  ),
};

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

  Future<void> _applyLocalDesktopPreset({required bool ollama, required bool sevenBillion}) async {
    final host = widget.host;
    final preset = ollama ? OpenAiProviderPreset.ollama : OpenAiProviderPreset.llamaServer;
    final model = sevenBillion
        ? (ollama ? 'hf.co/tencent/HY-MT1.5-7B-GGUF:Q4_K_M' : 'HY-MT1.5-7B-Q4_K_M')
        : (ollama ? 'hf.co/tencent/HY-MT1.5-1.8B-GGUF:Q4_K_M' : 'HY-MT1.5-1.8B-Q4_K_M');
    final nextSelection = host.cloudSelection.copyWith(textPreset: preset, textModel: model, useDeepL: false);
    await host.saveCloudConfig(selection: nextSelection, apiKey: '');
    await host.updatePreferences(host.preferences.copyWith(mode: TranslationMode.cloudByok));
    AppNavigator.toast(
      '已切换至${preset.displayName} · 混元 ${sevenBillion ? '7B 旗舰' : '1.8B 轻量'}（${preset.defaultBaseUrl}）',
    );
  }

  static ({String ollama, String llamaServer, String lanShare, String accelNote}) _commandsForClient(
    OfflineClientFormFactor client,
  ) => switch (client) {
    OfflineClientFormFactor.macos => (
      ollama: 'ollama run hf.co/tencent/HY-MT1.5-7B-GGUF:Q4_K_M',
      llamaServer: 'llama-server -m HY-MT1.5-7B-Q4_K_M.gguf --port 8080 -ngl 99 -c 4096',
      lanShare: 'OLLAMA_HOST=0.0.0.0 ollama serve  # 同 WiFi 手机/iPad/TV 直连',
      accelNote: 'macOS Apple Silicon 自动启用 Metal GPU 统一内存加速（16G+ 跑 7B 首字 <50ms；8G 改跑 1.8B）',
    ),
    OfflineClientFormFactor.linux => (
      ollama: 'ollama run hf.co/tencent/HY-MT1.5-7B-GGUF:Q4_K_M',
      llamaServer: 'llama-server -m HY-MT1.5-7B-Q4_K_M.gguf --host 0.0.0.0 --port 8080 -ngl 99 -c 4096',
      lanShare: 'OLLAMA_HOST=0.0.0.0:11434 ollama serve  # Ubuntu/Arch/HomeLab 全屋共享',
      accelNote: 'Linux 原生支持 NVIDIA CUDA / AMD ROCm / Vulkan 全层卸载（`-ngl 99`），掌机/8G 本建议换 1.8B',
    ),
    _ => (
      ollama: 'ollama run hf.co/tencent/HY-MT1.5-7B-GGUF:Q4_K_M',
      llamaServer: 'llama-server.exe -m HY-MT1.5-7B-Q4_K_M.gguf --host 0.0.0.0 --port 8080 -ngl 99 -c 4096',
      lanShare: 'set OLLAMA_HOST=0.0.0.0 && ollama serve  # 放行防火墙后手机/平板/电视直连',
      accelNote: 'Windows 独显 6GB+（RTX/Radeon）自动跑 7B CUDA/Vulkan（<55ms）；核显轻薄本推荐 1.8B',
    ),
  };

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
      final installedLegacyAsr = [
        for (final m in OfflineModelCatalog.legacyCompatibilityAsrModels)
          if (offline.packStatuses[m.modelId]?.state == OfflinePackInstallState.installed) m,
      ];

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
          // 02B · Category 1 — Speech Recognition Models (ASR ONLY)
          // ---------------------------------------------------------------
          SettingsGroup(
            title: activeClient.isDesktop
                ? '02B · 语音听写模型（听主播说话 → 转原文字幕 · 桌面精选 3 款）'
                : '02B · 语音听写模型（听主播说话 → 转原文字幕 · 精选 3 款）',
            children: [
              _categoryRoleHeader(
                context,
                icon: AppIcons.audioOnly,
                title: '负责“听懂主播说的话”并转成原文（非翻译模型）',
                subtitle: '已淘汰 6 款重叠旧模型，仅保留实测最优 3 款；全部内置 Silero VAD v5 静音过滤，防止歌回乱编台词。',
              ),
              if (activeClient == OfflineClientFormFactor.androidTv || activeClient == OfflineClientFormFactor.iosPhone)
                _notice(
                  context,
                  activeClient == OfflineClientFormFactor.androidTv
                      ? '电视端提示：2–4 GB 普通电视盒请勿下载 631 MB Nemotron 模型；优先使用局域网电脑主机或云端模式，6 GB+ 高配盒子可装轻量 Parakeet 110M / SenseVoice。'
                      : 'iPhone 提示：受 iOS 系统单进程内存限制，仅建议轻量 Parakeet 110M (130 MB) 或 SenseVoice (228 MB)，请勿在 iPhone 上加载 631 MB 大语音包。',
                ),
              for (final model in curatedAsr)
                _curatedModelCard(context, model, recommendedIds: activeTierRec.recommendedModelIds),
              if (installedLegacyAsr.isNotEmpty)
                ExpansionTile(
                  key: const ValueKey('offline-legacy-asr-expansion'),
                  title: Text('已安装的旧版兼容语音模型（${installedLegacyAsr.length}）'),
                  subtitle: const Text('已由上方 SenseVoice / Parakeet 替代，可在此清理释放空间'),
                  children: [
                    for (final model in installedLegacyAsr)
                      _curatedModelCard(context, model, recommendedIds: activeTierRec.recommendedModelIds),
                  ],
                ),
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
                subtitle: '与上方语音听写模型各司其职。Android 手机/平板支持内置 ML Kit + 混元 1.8B；macOS / Windows / Linux 电脑可跑混元 7B 冠军模型并共享给全屋 iPhone / iPad / 电视！',
              ),
              if (activeClient.supportsAndroidNativeMt) ...[
                _mlKitTierCard(context, offline, activeClient: activeClient, activeTier: activeTier),
                for (final model in OfflineModelCatalog.runnableTextModels)
                  _curatedModelCard(context, model, recommendedIds: activeTierRec.recommendedModelIds),
              ] else if (!activeClient.isDesktop)
                _appleOrTvQuickSwitchCard(context, activeClient),
              if (activeClient.isDesktop)
                _desktopPowerhouseCard(context, activeClient)
              else
                ExpansionTile(
                  key: const ValueKey('offline-desktop-powerhouse-expansion'),
                  leading: Icon(AppIcons.castDevice, color: Theme.of(context).colorScheme.primary),
                  title: const Text('Windows / macOS / Linux 电脑旗舰算力（混元 7B 冠军 · 局域网共享）'),
                  subtitle: const Text('家里电脑跑 7B 满血模型，Android / iPhone / iPad / 电视零费用接入'),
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
    final cmds = _commandsForClient(desktopClient);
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
                  '腾讯混元 HY-MT1.5 7B / 1.8B（${desktopClient.label} 本地与全屋共享主机）',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(color: tokens.brandSoft, borderRadius: BorderRadius.circular(6)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Text(
                    'WMT25 冠军',
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: tokens.brand, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
          Text(cmds.accelNote, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.primary)),
          Text(
            '优点：7B Q4_K_M (4.41 GB) / Q8_0 (7.6 GB) 达到 WMT25 30 语种冠军画质，免费断网；一台电脑还能通过局域网共享给全屋 Android / iPhone / iPad / 电视。\n'
            '缺点：7B 需 6 GB+ 显存或 16 GB+ 统一内存（核显/8G 本请改选 1.8B 按钮）。',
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
              'Ollama：${cmds.ollama}\nllama-server：${cmds.llamaServer}\n全屋共享：${cmds.lanShare}',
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
                key: const ValueKey('desktop-preset-ollama-18b'),
                onPressed: () => unawaited(_applyLocalDesktopPreset(ollama: true, sevenBillion: false)),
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
    final guide = _modelGuides[model.modelId];
    final fitsTier = recommendedIds.contains(model.modelId);
    final scheme = Theme.of(context).colorScheme;
    final tokens = LiveColorTokens.of(context);
    final isAsrModel = model.kind == OfflineModelKind.streamingAsr;
    final isHyMtModel = model.modelId == OfflineModelCatalog.hyMt15_18bQ4Km.modelId;
    final isPreferredAsr = isAsrModel && offline.preferredAsrModelId == model.modelId;
    final activeAsrBundle = isAsrModel
        ? offline.resolveInstalledAsrBundle(sourceLanguage: widget.host.preferences.sourceLanguage)
        : null;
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
                model.kind == OfflineModelKind.streamingAsr ? AppIcons.audioOnly : AppIcons.settingsLanguage,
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
          if (installed && isHyMtModel)
            SwitchListTile(
              key: const ValueKey('offline-hymt-toggle'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(
                '启用混元 1.8B 精译',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                offline.hyMtEnabled
                    ? '已开启：主播语音与 SC 使用 1.8B 字幕组级精译（关闭可切回纯 ML Kit 省电模式）'
                    : '已关闭：当前使用纯 ML Kit 极速翻译，不加载 1.8B 内存（模型文件保留在本地）',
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
                        TextButton.icon(
                          onPressed: busy
                              ? null
                              : () => unawaited(
                                  _run(model.modelId, () async {
                                    if (isPreferredAsr) await widget.host.setPreferredAsrModelId('');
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

  Widget _storageAndGuardrailFooter(BuildContext context, TranslationOfflineController offline) {
    final sourceLang = widget.host.preferences.sourceLanguage;
    final diskBytes = offline.packDiskBytes;
    final ramBytes = offline.estimatedRunningRamBytesFor(
      sourceLanguage: sourceLang,
      includeHyMt: widget.host.isHyMtActive || offline.hasInstalledHyMtModel,
    );
    final bundle = offline.resolveInstalledAsrBundle(sourceLanguage: sourceLang);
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
                ? '当前首选听写模型：${bundle.modelId}${offline.preferredAsrModelId == bundle.modelId ? '（手动首选）' : '（自动推荐）'} · 文本精译：${offline.hasInstalledHyMtModel ? '混元 1.8B' : '纯 ML Kit'}'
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
