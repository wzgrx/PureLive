final _kana = RegExp(r'[\p{Script=Hiragana}\p{Script=Katakana}]', unicode: true);
final _hangul = RegExp(r'\p{Script=Hangul}', unicode: true);
final _thai = RegExp(r'\p{Script=Thai}', unicode: true);
final _cyrillic = RegExp(r'\p{Script=Cyrillic}', unicode: true);
final _arabic = RegExp(r'\p{Script=Arabic}', unicode: true);
final _devanagari = RegExp(r'\p{Script=Devanagari}', unicode: true);
final _han = RegExp(r'\p{Script=Han}', unicode: true);
final _asciiLetter = RegExp('[a-zA-Z]');
final _titleLanguage = RegExp(
  r'[\[(【（](yue|cantonese|hk|fr|es|de|vi|id|pt|en|english|jp|ja|kr|ko)[\])】）]'
  r'|粤语|粵語|广东话|廣東話|\b(?:français|español|deutsch|tiếng việt|bahasa|português|english only)\b',
  caseSensitive: false,
);

/// Resolves a room-specific ASR hint without changing the configured text language.
String resolveEffectiveAsrLanguage({
  required String configuredSourceLanguage,
  String platformId = '',
  String roomTitle = '',
}) {
  final configured = configuredSourceLanguage.trim().toLowerCase();
  if (configured.isNotEmpty && configured != 'auto') {
    final normalized = configured.replaceAll('_', '-');
    if (const {'zh-hk', 'yue', 'zh-yue'}.contains(normalized)) return 'yue';
    return normalized.split('-').first;
  }
  if (_kana.hasMatch(roomTitle)) return 'ja';
  if (_hangul.hasMatch(roomTitle)) return 'ko';
  if (_thai.hasMatch(roomTitle)) return 'th';
  if (_cyrillic.hasMatch(roomTitle)) return 'ru';
  if (_arabic.hasMatch(roomTitle)) return 'ar';
  if (_devanagari.hasMatch(roomTitle)) return 'hi';
  final cue = _titleLanguage.firstMatch(roomTitle);
  if (cue != null) {
    final tag = (cue[1] ?? cue[0]!).toLowerCase();
    return switch (tag) {
      '粤语' || '粵語' || '广东话' || '廣東話' || 'cantonese' || 'hk' => 'yue',
      'français' => 'fr',
      'español' => 'es',
      'deutsch' => 'de',
      'tiếng việt' => 'vi',
      'bahasa' => 'id',
      'português' => 'pt',
      'english' || 'english only' => 'en',
      'jp' => 'ja',
      'kr' => 'ko',
      _ => tag,
    };
  }
  final platform = platformId.trim().toLowerCase();
  const chinese = {
    'huya',
    'douyu',
    'bilibili',
    'douyin',
    'kuaishou',
    'yy',
    'xiaohongshu',
    'weibo',
    'inke',
    'kugoulive',
    'looklive',
    'kilakila',
    'sixroom',
    'jdlive',
    'cc',
    'acfun',
    'baidulive',
    'missevan',
  };
  final hasHan = _han.hasMatch(roomTitle);
  if (chinese.contains(platform)) {
    return !hasHan && _asciiLetter.allMatches(roomTitle).take(8).length == 8 ? 'auto' : 'zh';
  }
  if (const {'niconico', 'twitcasting', 'showroom', 'fc2live', 'openrec', 'mildom'}.contains(platform)) return 'ja';
  if (const {'chzzk', 'soop', 'afreecatv', 'pandatv', 'pandalive', 'flextv'}.contains(platform)) return 'ko';
  if (hasHan) return 'zh';
  return platform == 'twitch' || platform == 'kick' ? 'en' : 'auto';
}

/// Request format used by a speech recognition endpoint.
enum SpeechWireProtocol {
  /// Upload audio as multipart form data to the transcriptions endpoint.
  multipartTranscriptions,

  /// Send audio as an input_audio content item in a chat request.
  chatInputAudio,
}

/// Connection defaults and cost estimates for speech recognition services.
enum CloudSpeechPreset {
  /// Reuse the configured text translation service.
  inheritTextProvider(
    id: 'inherit',
    displayName: '跟随文本翻译服务商',
    defaultBaseUrl: '',
    defaultModel: 'whisper-1',
    requiresApiKey: false,
    wireProtocol: SpeechWireProtocol.multipartTranscriptions,
    centsPerMinute: 0.6,
  ),

  /// Groq Whisper Large v3 Turbo.
  groqWhisperTurbo(
    id: 'groq_whisper',
    displayName: 'Groq (Whisper Large v3 Turbo)',
    defaultBaseUrl: 'https://api.groq.com/openai/v1',
    defaultModel: 'whisper-large-v3-turbo',
    requiresApiKey: true,
    wireProtocol: SpeechWireProtocol.multipartTranscriptions,
    centsPerMinute: 0.067,
  ),

  /// Alibaba Cloud DashScope Qwen3-ASR-Flash.
  dashscopeQwenAsr(
    id: 'dashscope_qwen_asr',
    displayName: '阿里云百炼 (Qwen3-ASR-Flash)',
    defaultBaseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
    defaultModel: 'qwen3-asr-flash',
    requiresApiKey: true,
    wireProtocol: SpeechWireProtocol.chatInputAudio,
    centsPerMinute: 0.25,
  ),

  /// DashScope Qwen3-ASR streaming transcription.
  dashscopeQwenRealtime(
    id: 'dashscope_qwen_realtime',
    displayName: '阿里云百炼流式 (Qwen3-ASR-Flash-Realtime · 16kHz)',
    defaultBaseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
    defaultModel: 'qwen3-asr-flash-realtime',
    defaultRealtimeWsUrl: 'wss://dashscope.aliyuncs.com/api-ws/v1/realtime?model=qwen3-asr-flash-realtime',
    requiresApiKey: true,
    wireProtocol: SpeechWireProtocol.chatInputAudio,
    centsPerMinute: 0.25,
  ),

  /// Deepgram Nova-3 streaming transcription.
  deepgramNova3(
    id: 'deepgram_nova3',
    displayName: 'Deepgram (Nova-3 流式 · 16kHz)',
    defaultBaseUrl: 'https://api.deepgram.com/v1',
    defaultModel: 'nova-3',
    defaultRealtimeWsUrl:
        'wss://api.deepgram.com/v1/listen?model=nova-3&encoding=linear16&sample_rate=16000'
        '&channels=1&interim_results=true&punctuate=true',
    requiresApiKey: true,
    wireProtocol: SpeechWireProtocol.multipartTranscriptions,
    centsPerMinute: 0.43,
  ),

  /// OpenAI GPT-4o Mini Transcribe.
  openaiMiniTranscribe(
    id: 'openai_transcribe',
    displayName: 'OpenAI (GPT-4o Mini Transcribe)',
    defaultBaseUrl: 'https://api.openai.com/v1',
    defaultModel: 'gpt-4o-mini-transcribe',
    requiresApiKey: true,
    wireProtocol: SpeechWireProtocol.multipartTranscriptions,
    centsPerMinute: 0.3,
  ),

  /// SiliconFlow SenseVoiceSmall.
  siliconflowSenseVoice(
    id: 'siliconflow_asr',
    displayName: '硅基流动 (SenseVoiceSmall)',
    defaultBaseUrl: 'https://api.siliconflow.cn/v1',
    defaultModel: 'FunAudioLLM/SenseVoiceSmall',
    requiresApiKey: true,
    wireProtocol: SpeechWireProtocol.multipartTranscriptions,
    centsPerMinute: 0.05,
  ),

  /// Local or LAN GPU speech server.
  localGpuAsr(
    id: 'local_gpu_asr',
    displayName: '局域网 / 本机独显语音服务 (Qwen3-ASR / Whisper)',
    defaultBaseUrl: 'http://127.0.0.1:8000/v1',
    defaultModel: 'Qwen/Qwen3-ASR-1.7B',
    requiresApiKey: false,
    wireProtocol: SpeechWireProtocol.multipartTranscriptions,
    centsPerMinute: 0,
  ),

  /// User-configured OpenAI-compatible speech service.
  customOpenAiSpeech(
    id: 'custom_speech',
    displayName: '自定义 OpenAI 兼容语音服务',
    defaultBaseUrl: '',
    defaultModel: 'whisper-1',
    requiresApiKey: true,
    wireProtocol: SpeechWireProtocol.multipartTranscriptions,
    centsPerMinute: 0.3,
  );

  new({
    required this.id,
    required this.displayName,
    required this.defaultBaseUrl,
    required this.defaultModel,
    required this.requiresApiKey,
    required this.wireProtocol,
    required this.centsPerMinute,
    this.defaultRealtimeWsUrl = '',
  });

  /// Stable preset identifier.
  final String id;

  /// Human-readable service label.
  final String displayName;

  /// API root, empty for inherited or user-supplied endpoints.
  final String defaultBaseUrl;

  /// Model identifier sent to the service by default.
  final String defaultModel;

  /// Streaming endpoint, empty for HTTP-only presets.
  final String defaultRealtimeWsUrl;

  /// Whether this preset requires a separate API key.
  final bool requiresApiKey;

  /// Audio request format.
  final SpeechWireProtocol wireProtocol;

  /// Estimated cost in cents per minute of audio.
  final double centsPerMinute;
}
