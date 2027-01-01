/// How the provider represents streamed content.
enum SseContentMode {
  /// Each chunk adds text.
  incrementalDelta,

  /// Each chunk replaces all prior text.
  cumulativeSnapshot,
}

/// Model-specific chat completion options and rates in cents per million tokens.
final class CloudModelProfile {
  const new _({
    required this.sseContentMode,
    required this.useMaxCompletionTokens,
    required this.omitTemperature,
    required this.thinkingPayload,
    required this.isQwenMt,
    required this.isDedicatedMt,
    required this.supportsDedicatedMtTerms,
    required this.supportsStreamUsageOption,
    required this.inputTokenCentsPer1M,
    required this.outputTokenCentsPer1M,
    required this.cachedInputTokenCentsPer1M,
  });

  /// How to assemble content frames.
  final SseContentMode sseContentMode;

  /// Use max_completion_tokens instead of max_tokens.
  final bool useMaxCompletionTokens;

  /// Skip unsupported temperature overrides.
  final bool omitTemperature;

  /// Provider-specific reasoning controls.
  final Map<String, Object?> thinkingPayload;

  /// Use the dedicated translation schema.
  final bool isQwenMt;

  /// Expects a single plain-text translation instruction per request.
  final bool isDedicatedMt;

  /// Accepts a terminology block before the translation instruction.
  final bool supportsDedicatedMtTerms;

  /// Request a final usage frame.
  final bool supportsStreamUsageOption;

  /// Uncached prompt rate.
  final double inputTokenCentsPer1M;

  /// Generated token rate.
  final double outputTokenCentsPer1M;

  /// Cached prompt rate.
  final double cachedInputTokenCentsPer1M;
}

/// Resolves protocol options and prices independently of inference placement.
CloudModelProfile resolveCloudModelProfile({
  required String providerId,
  required String host,
  required String model,
  required bool disableThinking,
  required bool isLocalLlamaServer,
  required bool isLocalOllama,
  double? fallbackInputCentsPer1M,
  double? fallbackOutputCentsPer1M,
}) {
  final name = model.trim().toLowerCase();
  final slug = name.substring(name.lastIndexOf('/') + 1);
  final mt = slug.startsWith('qwen-mt');
  final isDedicatedMt =
      !mt &&
      (slug.startsWith('hunyuan-mt') ||
          slug.startsWith('hy-mt') ||
          slug.startsWith('seed-x') ||
          slug.contains('nllb') ||
          slug.startsWith('opus-mt') ||
          slug.contains('helsinki-nlp') ||
          slug.contains('madlad') ||
          slug.startsWith('towerinstruct') ||
          slug.startsWith('tower-'));
  final supportsDedicatedMtTerms = slug.startsWith('hy-mt1.5') || slug.startsWith('hy-mt3') || slug == 'hy-mt';
  final reasoning = const ['gpt-5', 'o1', 'o3', 'o4'].any(name.startsWith);
  final llama = isLocalLlamaServer || providerId == 'llama_server';
  final ollama = isLocalOllama || providerId == 'ollama';
  final go = providerId.startsWith('opencode_go') || host == 'opencode.ai' || host.endsWith('.opencode.ai');
  final deepSeek = name.startsWith('deepseek-flash') || name.startsWith('deepseek-v4');
  final options = <String, Object?>{};
  if (disableThinking && !mt && (!isDedicatedMt || slug.contains('30b'))) {
    if (llama) {
      options['chat_template_kwargs'] = const {'enable_thinking': false};
    } else if (ollama) {
      options['think'] = false;
    } else if (deepSeek ||
        name.startsWith('deepseek-reasoner') ||
        (name == 'deepseek-chat' && (go || providerId == 'deepseek' || host.contains('deepseek.com')))) {
      options['thinking'] = const {'type': 'disabled'};
      if (go) options['reasoning_effort'] = 'none';
    } else if (providerId == 'gemini_openai' ||
        host == 'generativelanguage.googleapis.com' ||
        name.startsWith('gemini-')) {
      options['reasoning_effort'] = switch (name) {
        _ when name.contains('-pro') || name.startsWith('gemini-4') => 'low',
        _ when name.startsWith('gemini-3') => 'minimal',
        _ => 'none',
      };
    } else if (name.contains('qwen3') || const ['qwen-plus', 'qwen-turbo', 'qwen-flash'].any(name.startsWith)) {
      options['enable_thinking'] = false;
    }
  }

  // Route pricing takes precedence over the underlying model.
  final input = fallbackInputCentsPer1M ?? 15.0;
  final (prompt, cached, output) = switch (name) {
    _ when llama || ollama => (0.0, 0.0, 0.0),
    _ when providerId == 'opencode_go_fast' => (30.0, 3.0, 120.0),
    _ when go => (15.0, 1.5, 60.0),
    _ when deepSeek => (27.0, 2.7, 42.0),
    _ when name.startsWith('gpt-4o-mini') => (15.0, 7.5, 60.0),
    _ when name.startsWith('gpt-5-nano') => (5.0, 0.5, 40.0),
    _ when name.startsWith('gpt-5-mini') => (25.0, 2.5, 200.0),
    _ when mt && name.contains('plus') => (50.0, 25.0, 150.0),
    _ when mt && (name.contains('flash') || name.contains('lite')) => (10.0, 5.0, 30.0),
    _ when name.startsWith('gemini-2.5-flash-lite') => (10.0, 2.5, 40.0),
    _ when name.startsWith('gemini-2.5-flash') => (30.0, 7.5, 250.0),
    _ => (input, input, fallbackOutputCentsPer1M ?? 60.0),
  };
  return CloudModelProfile._(
    sseContentMode: mt && name.contains('plus') ? SseContentMode.cumulativeSnapshot : SseContentMode.incrementalDelta,
    useMaxCompletionTokens: reasoning,
    omitTemperature: reasoning,
    thinkingPayload: Map.unmodifiable(options),
    isQwenMt: mt,
    isDedicatedMt: isDedicatedMt,
    supportsDedicatedMtTerms: supportsDedicatedMtTerms,
    supportsStreamUsageOption: mt || (!llama && !ollama),
    inputTokenCentsPer1M: prompt,
    cachedInputTokenCentsPer1M: cached,
    outputTokenCentsPer1M: output,
  );
}
