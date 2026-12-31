import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_models.dart';
import 'package:pure_live/shared/translate/translation_offline_controller.dart';

/// Friendly name of the engine selected for this session.
String translationEngineLabel(TranslationHost host) => switch (host.preferences.mode) {
  TranslationMode.localOffline => '本机离线',
  TranslationMode.companion => '局域网主机',
  TranslationMode.cloudByok => host.cloudSelection.summary,
};

/// Whether the selected cloud configuration still needs speech recognition setup.
bool translationNeedsSpeechSetup(TranslationHost host) {
  final cloud = host.cloudSelection;
  if (cloud.hasDecoupledSpeechProvider) {
    return cloud.speechPreset.requiresApiKey && host.maskedSpeechApiKey == '未配置';
  }
  return cloud.useDeepL || !{'openai', 'groq'}.contains(cloud.textPreset.name);
}

String _normalizeLangCode(String code) => code.trim().toLowerCase().split(RegExp('[-_]')).first;

/// Whether Android local offline mode is running on Hy-MT3 alone without the target ML Kit pack.
bool translationNeedsOptionalMlKitAcceleration(TranslationHost host) {
  final prefs = host.preferences;
  if (prefs.mode != TranslationMode.localOffline) return false;
  if (!host.offline.nativeSupported || !host.offline.hasInstalledHyMtModel) return false;
  final target = _normalizeLangCode(prefs.targetLanguage);
  if (target.isEmpty || target == 'en') return false;
  return !host.offline.installedLanguages.contains(target);
}

/// Distinct diagnostic categories rendered by [TranslationEngineStatusStrip].
enum TranslationEngineDiagnosticKind {
  /// Master switch is off.
  disabled,

  /// Active and ready.
  active,

  /// Probing video hardware decode or warming up offline engines.
  probing,

  /// Recording preempted speech translation temporarily.
  recordPreempted,

  /// Guardrail banner paused/degraded translation.
  guardPaused,

  /// Software video decode paused local speech while keeping text/CC active.
  softwareDecode,

  /// Device hardware does not meet offline admission (RAM/ABI/Standard build).
  hardwareLimited,

  /// Genuinely missing API key, companion host, ASR bundle, or required MT model.
  setupRequired,

  /// Runtime error occurred.
  failed,
}

/// Resolved presentation model for [TranslationEngineStatusStrip].
@immutable
final class TranslationEngineDiagnostic {
  /// Creates an immutable status presentation model.
  const new({required this.kind, required this.badge, required this.message, this.actionLabel, this.footnote});

  /// Visual category controlling container color, icon, and CTA.
  final TranslationEngineDiagnosticKind kind;

  /// Short status label shown on the trailing side of the header row.
  final String badge;

  /// Specific, honest diagnostic message.
  final String message;

  /// Optional contextual CTA button label (`null` hides the button).
  final String? actionLabel;

  /// Optional non-blocking secondary note (e.g. VAD notice or optional ML Kit tip).
  final String? footnote;
}

/// Configuration diagnostics strictly for genuinely missing credentials, models,
/// or incompatible stream protocols (never conflated with hardware/probing states).
String? translationConfigurationIssue(TranslationHost host) {
  final prefs = host.preferences;
  final wantTextMt = prefs.needsAnyTextTranslation(isLandscape: host.isLandscapeViewport);
  if (prefs.mode == TranslationMode.companion) {
    if (host.companionHost.isEmpty) return '请填写主机地址与配对密钥，然后探测连接。';
    if (!host.companionConnected) return '主机尚未通过健康探测，请检查地址与配对状态。';
    return null;
  }
  if (prefs.mode == TranslationMode.cloudByok) {
    final cloud = host.cloudSelection;
    if (wantTextMt && (cloud.useDeepL || cloud.textPreset.requiresApiKey) && host.maskedApiKey == '未配置') {
      return '当前服务商尚未配置 API Key。';
    }
    if (prefs.inputSource == TranslationInputSource.speechOnly && translationNeedsSpeechSetup(host)) {
      return cloud.hasDecoupledSpeechProvider
          ? '独立云端语音服务（${cloud.speechPreset.displayName}）尚未配置 API Key。'
          : '语音识别需配置独立云端语音服务（如 Groq Whisper / 阿里云百炼）或局域网主机。';
    }
    return null;
  }
  final hasHyMt = host.offline.hasInstalledHyMtModel;
  if (wantTextMt && !host.offline.nativeSupported && !hasHyMt) {
    if (host.offline.isDesktopPlatform) {
      return '尚未下载本机离线翻译模型（Hy-MT3-1.8B），请前往离线模型管理下载，或切换为「仅原文」实时字幕。';
    }
    return '当前平台未启用本机离线神经翻译，请前往离线模型管理或配置局域网主机 / 云端 API。';
  }
  final target = _normalizeLangCode(prefs.targetLanguage);
  final source = _normalizeLangCode(prefs.sourceLanguage);
  final effectiveSource = _normalizeLangCode(host.activeEffectiveAsrLanguage);
  if (wantTextMt && host.offline.nativeSupported && !hasHyMt) {
    if (host.offline.lastListError != null) return '查询本机 ML Kit 语言包失败：${host.offline.lastListError}';
    final installed = {...host.offline.installedLanguages, 'en'};
    if (target.isNotEmpty && !installed.contains(target)) {
      return '缺少目标语言包（$target），请前往离线模型管理下载后才能译为目标语言。';
    }
    final checkSource = source != 'auto' ? source : effectiveSource;
    if (checkSource.isNotEmpty && checkSource != 'auto' && !installed.contains(checkSource)) {
      return '缺少直播源语言包（$checkSource），请前往离线模型管理下载，或下载混元 Hy-MT3 通用模型。';
    }
  }
  if (prefs.inputSource != TranslationInputSource.existingSubtitleOnly) {
    if (!TranslationOfflineController.supportsLocalAsrForLanguage(prefs.sourceLanguage)) {
      return '当前语言暂不支持本机离线语音识别，请切换为弹幕翻译、已有字幕或云端 Whisper。';
    }
    final bundle = host.offline.resolveInstalledAsrBundle(sourceLanguage: prefs.sourceLanguage);
    if (bundle == null) {
      if (source == 'zh') {
        return '尚未下载中文离线语音模型：请前往离线模型管理下载「X-ASR 480ms」或「Paraformer 中文专精」以识别中文主播说话。';
      }
      if (source == 'ja' || source == 'ko' || source == 'yue') {
        return '尚未下载多语种离线语音模型：请前往离线模型管理下载对应「TinyASR 专项包」或「SenseVoice-Small」以识别日/韩/粤语主播说话。';
      }
      if (const {'th', 'vi', 'id', 'ms', 'tl', 'my', 'km', 'lo', 'hi', 'ar', 'fa', 'ur', 'ta', 'bn'}.contains(source)) {
        return '尚未下载东南亚/东方多语语音模型：请前往离线模型管理下载对应「TinyASR 专项包」或「Dolphin-Small」以识别该语种直播。';
      }
      return '尚未下载离线语音识别模型：请前往离线模型管理下载对应语言包（英文 Peel Listen 1 / 中文 X-ASR / 多语 SenseVoice / TinyASR 专项包）。';
    }
  }
  return null;
}

/// Derives a precise, non-misleading UI diagnostic for [TranslationEngineStatusStrip].
TranslationEngineDiagnostic resolveTranslationEngineDiagnostic(TranslationHost host) {
  final prefs = host.preferences;
  if (!prefs.enabled) {
    return const TranslationEngineDiagnostic(
      kind: TranslationEngineDiagnosticKind.disabled,
      badge: '已关闭',
      message: '开启后按当前引擎运行',
    );
  }
  final snap = host.snapshot;
  final guard = host.activeGuardBanner;
  if (snap.reason == TranslationStateReason.recordPreempted) {
    return TranslationEngineDiagnostic(
      kind: TranslationEngineDiagnosticKind.recordPreempted,
      badge: '录制让渡',
      message: guard?.message ?? '录制任务进行中，语音字幕已临时让渡，录制结束后自动恢复。',
    );
  }
  if (snap.state == TranslationRuntimeState.failed) {
    final msg = snap.message.isNotEmpty ? '离线引擎异常：${snap.message}' : '离线语音或翻译引擎运行失败，请查看设置或重试。';
    return TranslationEngineDiagnostic(
      kind: TranslationEngineDiagnosticKind.failed,
      badge: '运行异常',
      message: msg,
      actionLabel: '查看设置 / 重试',
    );
  }
  if (prefs.mode == TranslationMode.localOffline && snap.reason == TranslationStateReason.hardwareUnsupported) {
    return TranslationEngineDiagnostic(
      kind: TranslationEngineDiagnosticKind.hardwareLimited,
      badge: '硬件受限',
      message: snap.message.isNotEmpty ? snap.message : '当前设备不满足本机离线语音与翻译准入条件，请改用云端 API 或局域网主机。',
      actionLabel: '切换云端 / 局域网主机',
    );
  }
  final setupIssue = translationConfigurationIssue(host);
  if (setupIssue != null) {
    return TranslationEngineDiagnostic(
      kind: TranslationEngineDiagnosticKind.setupRequired,
      badge: '待配置',
      message: setupIssue,
      actionLabel: '前往配置 / 下载模型',
    );
  }
  if (snap.reason == TranslationStateReason.softwareVideoDecode) {
    return TranslationEngineDiagnostic(
      kind: TranslationEngineDiagnosticKind.softwareDecode,
      badge: '软解模式',
      message: snap.message.isNotEmpty ? snap.message : '当前视频使用软件解码，已暂停离线语音识别，原始字幕和文字翻译仍可用。',
      actionLabel: '查看设置 / 切换方案',
    );
  }
  if (snap.state == TranslationRuntimeState.preparing || snap.reason == TranslationStateReason.hwDecodeProbing) {
    return TranslationEngineDiagnostic(
      kind: TranslationEngineDiagnosticKind.probing,
      badge: '检测中',
      message: snap.message.isNotEmpty ? snap.message : '正在检测视频硬件解码与离线引擎状态…',
    );
  }
  if (guard != null) {
    return TranslationEngineDiagnostic(
      kind: TranslationEngineDiagnosticKind.guardPaused,
      badge: '已暂停',
      message: guard.message,
      actionLabel: '查看设置',
    );
  }
  if (host.activeRoomKey.isNotEmpty &&
      snap.state == TranslationRuntimeState.unavailable &&
      prefs.inputSource != TranslationInputSource.existingSubtitleOnly) {
    if (host.audioObservationUnavailable) {
      return const TranslationEngineDiagnostic(
        kind: TranslationEngineDiagnosticKind.softwareDecode,
        badge: '暂不支持',
        message: '当前直连流协议暂不支持被动音频采集，请切换 FLV/HLS 线路或启用弹幕翻译。',
        actionLabel: '查看设置',
      );
    }
    if (!host.hasObservableAudioInput) {
      return const TranslationEngineDiagnostic(
        kind: TranslationEngineDiagnosticKind.probing,
        badge: '准备中',
        message: '正在切换到可采集音频的中继线路以启用离线语音字幕…',
      );
    }
    if (snap.message.isNotEmpty) {
      return TranslationEngineDiagnostic(
        kind: TranslationEngineDiagnosticKind.softwareDecode,
        badge: '暂不可用',
        message: snap.message,
        actionLabel: '查看设置',
      );
    }
  }
  if (!host.isRuntimeActive) {
    return const TranslationEngineDiagnostic(
      kind: TranslationEngineDiagnosticKind.probing,
      badge: '准备中',
      message: '正在初始化翻译引擎…',
    );
  }
  final pureSource = prefs.isPureSourceTranscription(isLandscape: host.isLandscapeViewport);
  if (pureSource) {
    return TranslationEngineDiagnostic(
      kind: TranslationEngineDiagnosticKind.active,
      badge: '仅原文运行',
      message: host.latencyMetrics.summary,
      footnote: host.vadFallbackNotice != null ? '语音门控提示：${host.vadFallbackNotice}' : '纯原文字幕模式 · 翻译引擎已休眠（零额外翻译内存与算力占用）',
    );
  }
  final optionalMlKitTip = translationNeedsOptionalMlKitAcceleration(host)
      ? '当前由 Hy-MT3 独立驱动 · 可选装 30 MB ML Kit 语言包提速草稿预览与高频弹幕'
      : null;
  return TranslationEngineDiagnostic(
    kind: TranslationEngineDiagnosticKind.active,
    badge: '运行中',
    message: host.latencyMetrics.summary,
    footnote: host.vadFallbackNotice != null ? '语音门控提示：${host.vadFallbackNotice}' : optionalMlKitTip,
  );
}

/// Compact live engine diagnostics with accurate status badges and contextual routes.
class TranslationEngineStatusStrip extends StatelessWidget {
  /// Creates the status strip inside the existing fluid sheet shell.
  const new({required this.host, required this.onOpenSettings, super.key});

  /// Current application translation coordinator.
  final TranslationHost host;

  /// Opens complete engine configuration and model management.
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final pal = StudioTranslatePalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    final diag = resolveTranslationEngineDiagnostic(host);
    final isError =
        diag.kind == TranslationEngineDiagnosticKind.setupRequired ||
        diag.kind == TranslationEngineDiagnosticKind.failed;
    final isWarn =
        diag.kind == TranslationEngineDiagnosticKind.hardwareLimited ||
        diag.kind == TranslationEngineDiagnosticKind.softwareDecode ||
        diag.kind == TranslationEngineDiagnosticKind.guardPaused;
    final isProbing = diag.kind == TranslationEngineDiagnosticKind.probing;
    final bg = isError
        ? scheme.errorContainer
        : isWarn
        ? pal.warnSoft
        : pal.soft;
    final accent = isError
        ? pal.red
        : isWarn
        ? pal.warn
        : pal.brand;
    return Container(
      key: ValueKey('translate-status-strip-${diag.kind.name}'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: AppRadii.md,
        border: isWarn ? Border.all(color: pal.warn.withValues(alpha: 0.28)) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            spacing: 10,
            children: [
              if (isProbing)
                SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2, color: accent))
              else
                Icon(isWarn ? AppIcons.settingsCompatMode : AppIcons.settingsHardwareDecoding, color: accent),
              Expanded(child: Text(translationEngineLabel(host), style: Theme.of(context).textTheme.titleSmall)),
              Text(
                diag.badge,
                key: const ValueKey('translate-status-badge'),
                style: Theme.of(context).textTheme.labelLarge?.emphasis
                    .copyWith(color: isError || isWarn ? accent : null),
              ),
            ],
          ),
          Text(diag.message, style: Theme.of(context).textTheme.bodySmall),
          if (diag.footnote case final note?)
            Text(
              note,
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: host.vadFallbackNotice != null ? scheme.error : pal.dim),
            ),
          if (diag.actionLabel case final label?)
            if (isError)
              FilledButton.icon(onPressed: onOpenSettings, icon: const Icon(AppIcons.settings), label: Text(label))
            else
              FilledButton.tonalIcon(
                onPressed: onOpenSettings,
                icon: const Icon(AppIcons.settings),
                label: Text(label),
              ),
        ],
      ),
    );
  }
}
