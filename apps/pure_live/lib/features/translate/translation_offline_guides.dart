import 'package:flutter/foundation.dart';
import 'package:live_translate/live_translate.dart';

/// Curated metadata explaining each offline model's exact role, measured speed,
/// hardware gate, and pros/cons in the offline settings page.
@immutable
final class CuratedOfflineModelGuide {
  /// Creates a curated model guide entry.
  const new({
    required this.badge,
    required this.roleSummary,
    required this.measuredStats,
    required this.pros,
    required this.cons,
  });

  /// Short status/tier badge displayed on the model card.
  final String badge;

  /// One-line summary of the model's exact role.
  final String roleSummary;

  /// Measured size, speed, memory, and hardware gate summary.
  final String measuredStats;

  /// Key strengths.
  final String pros;

  /// Honest trade-offs or hardware caveats.
  final String cons;
}

/// Curated guides keyed by `OfflineModelManifest.modelId`.
const Map<String, CuratedOfflineModelGuide> curatedOfflineModelGuides = {
  'x-asr-480ms-zh-en-punct-int8': CuratedOfflineModelGuide(
    badge: '中文真流式首选',
    roleSummary: 'X-ASR 480ms 真流式普通话 + 中英混说语音听写（原生标点 · 低延迟音画同步）',
    measuredStats: '体积 161 MB · 实测 RTF 0.088 · 0 强制切段 · 内存 ~195 MB',
    pros: '真正 O(1) 480ms 流式边听边出字，自带原生中文标点（无需额外安装标点包），电竞与口播直播音画同步更稳',
    cons: '仅识别普通话与中英混说词汇（看粤/日/韩/纯英文直播会自动切回对应语种模型，也可随时切换回 Paraformer 备用）',
  ),
  'paraformer-zh-2024-03-09': CuratedOfflineModelGuide(
    badge: '中文备用/高速',
    roleSummary: '阿里官方通用普通话 + 中英混说语音听写（虎牙 / 斗鱼 / B站 / 抖音中文游戏与聊天直播）',
    measuredStats: '体积 217 MB · 实测 RTF 0.025（40× 实时）· 冷启 1.3s · 内存 ~215 MB',
    pros: '实测击败川渝方言版 / FireRedASR2 / FunASR-Nano：体积更小、启动快 2.6×、绝不吐外语乱码，中英电竞词（ID/A/GG）识别更稳',
    cons: '仅识别普通话与中英混说词汇（看粤语/日语/韩语/纯英文直播会自动切回对应语种模型）',
  ),
  'parakeet-tdt-110m-en-int8': CuratedOfflineModelGuide(
    badge: '轻量英文首选',
    roleSummary: '轻量英文语音听写（Twitch / YouTube 英文游戏与新闻直播）+ 内置 Silero VAD v6.3',
    measuredStats: '体积 130 MB · 实测 WER 9.8% · RTF 0.040 · 内存 ~175 MB',
    pros: '体积最小、速度极快不发热、自带原生英文标点，进入英文直播间自动启用',
    cons: '仅识别英文（看中文/日语/韩语直播会自动切换至 Paraformer 或 SenseVoice）',
  ),
  'sensevoice-small-int8-2025': CuratedOfflineModelGuide(
    badge: '日/韩/粤/多语首选',
    roleSummary: '日 / 韩 / 粤 / 中 / 英 5 语合一语音听写 + 自动语种锁定 + 自动标点',
    measuredStats: '体积 228 MB · 实测日 16.8% / 韩 21.9% / 英 7.2% · RTF 0.035–0.049',
    pros: '实测击败全部日韩专用大包（日语 VTuber / 韩语自然口播 / 粤语 / 英文均第一梯队），自动按平台锁定语种防乱码',
    cons: '纯中文高噪游戏直播建议加装上方 Paraformer 中文专精，避免极嘈杂音效下的跨语种误判',
  ),
  'nemotron-streaming-en-0.6b-int8': CuratedOfflineModelGuide(
    badge: '旗舰英文真流式',
    roleSummary: 'O(1) 真流式英文旗舰听写（极速口播、重口音、嘈杂电竞赛事）',
    measuredStats: '体积 631 MB · 真流式 RTF 0.19 · 内存 ~340 MB',
    pros: '真正 O(1) 流式边听边出字，快语速近乎零漏词，英文准确度第一梯队',
    cons: '体积偏大、仅支持英文，中低配手机/电视/iPhone 不建议开启（防过热或杀后台）',
  ),
  'parakeet-tdt-0.6b-v3-int8': CuratedOfflineModelGuide(
    badge: '桌面 25 语种旗舰',
    roleSummary: '欧美 25 语种超高精度听写（英/西/法/德/俄/意/葡/荷/波/乌克兰等官方 25 语）',
    measuredStats: '体积 641 MB · 电脑端实测 RTF 0.054–0.057 · 内存 ~420 MB',
    pros: '欧美 25 语种 SOTA 识别准确度，原生标点与大小写，适合 Windows / macOS / Linux 电脑看欧美外语直播',
    cons: '体积与算力要求偏高，仅支持欧洲 25 语（不含亚洲/中东语种），仅推荐 12 GB+ 内存电脑或旗舰平板',
  ),
  'dolphin-small-ctc-int8-2025': CuratedOfflineModelGuide(
    badge: '东南亚/东方 40 语专精',
    roleSummary: '泰语 / 越南语 / 印尼语 / 阿拉伯语 / 印地语等 40 东方语种 + 22 方言语音听写',
    measuredStats: '体积 239 MB · 实测 RTF 0.068–0.079 · 冷启 ~0.8s · 内存 ~230 MB',
    pros: '开源 Apache-2.0 实测泰语与越南语直播识别准确流畅，补齐 SenseVoice 覆盖空白，按语种自动激活',
    cons: '输出无标点；普通话仍优先 Paraformer，日/韩/粤仍优先 SenseVoice',
  ),
  'punct-ct-transformer-zh-en-int8': CuratedOfflineModelGuide(
    badge: '中文标点可选增强',
    roleSummary: '为 Paraformer / Dolphin 无标点中文定稿自动补齐「，。？！」（仅对含汉字定稿生效）',
    measuredStats: '体积 72 MB · 实测加载 324 ms · 句均 2–4 ms · 内存 ~95 MB',
    pros: '让中文游戏/新闻口播字幕断句更清晰、喂给翻译模型质量更高；严格限制仅作用于含汉字定稿，绝不污染纯英文字幕',
    cons: '可选配件，需额外约 95 MB 运行内存（未安装时完全不影响离线听写正常运行）',
  ),
  'peel-listen-1-46mb-int8': CuratedOfflineModelGuide(
    badge: '默认轻量英文 · 44MB',
    roleSummary: 'Peel Listen 1 46MB 轻量英文语音听写（Twitch / YouTube 英文直播 · 原生热词增强 · Apache-2.0）',
    measuredStats: '体积 44 MB · 实测 RTF 0.025 · 热词注入 · 内存 ~130 MB',
    pros: '体积仅为 Parakeet 110M 的 1/3，支持房间术语表 BPE 热词增强，低端手机与平板也能流畅听英文直播',
    cons: '仅识别英文（无内置标点时会自动整理断句；强口音或极速英文可选下方 71MB 或 Nemotron 旗舰）',
  ),
  'peel-listen-1-71mb-int8': CuratedOfflineModelGuide(
    badge: '高精度轻量英文 · 68MB',
    roleSummary: 'Peel Listen 1 71MB 高精度英文语音听写（重口音 / 电竞解说 · 热词增强 · Apache-2.0）',
    measuredStats: '体积 68 MB · 实测 RTF 0.032 · 热词注入 · 内存 ~160 MB',
    pros: '相比 46MB 版进一步降低词错率，保留小体积、低内存与房间热词增强，适合中高配手机与电脑',
    cons: '仅识别英文（看中/日/韩/多语直播会自动切换至对应语言模型）',
  ),
  'tinylid-v10': CuratedOfflineModelGuide(
    badge: '极速语种路由 · 3.7MB',
    roleSummary: 'Telegram TinyLID v10 78 语种实时语种识别（与主 Silero VAD 共享语音段 · 零重复 VAD）',
    measuredStats: '体积 3.7 MB · 实测 14–20 ms / 段 · 准确率 100%（中/英/日/韩/粤/静音）· 内存 ~36 MB',
    pros: '仅 3.7 MB 即可在“自动识别”模式下自动路由 TinyASR 专项语种包，直接复用主 Silero VAD 切分结果，零冗余开销',
    cons: '仅负责语种自动判别路由，需配合下方任意语音听写模型使用',
  ),
  'tinyasr-ja': CuratedOfflineModelGuide(
    badge: 'TinyASR 日语 · 37MB',
    roleSummary: 'Telegram TinyASR v10 日语专精（VTuber / 游戏 / 杂谈 · 复用主 VAD · Apache-2.0）',
    measuredStats: '体积 37 MB · 实测 RTF 0.015（65× 实时）· 原生标点 · 内存 ~96 MB',
    pros: '体积仅为 SenseVoice 的 1/6，纯 Rust 原生内核零额外依赖，原生输出日语标点且支持热词增强',
    cons: '仅识别日语；非自动模式下需选择日语源语或配合 TinyLID 自动路由',
  ),
  'tinyasr-ko': CuratedOfflineModelGuide(
    badge: 'TinyASR 韩语 · 36MB',
    roleSummary: 'Telegram TinyASR v10 韩语专精（SOOP / CHZZK 韩语直播 · Apache-2.0）',
    measuredStats: '体积 36 MB · 实测 RTF 0.014（71× 实时）· 原生标点 · 内存 ~96 MB',
    pros: '极低体积与极速解码，手机端长时间看韩语直播发热更低，原生保留韩文词间空格',
    cons: '仅识别韩语',
  ),
  'tinyasr-yue': CuratedOfflineModelGuide(
    badge: 'TinyASR 粤语 · 38MB',
    roleSummary: 'Telegram TinyASR v10 粤语专精（香港 / 广东粤语直播 · Apache-2.0）',
    measuredStats: '体积 38 MB · 实测 RTF 0.018（55× 实时）· 原生中文标点 · 内存 ~96 MB',
    pros: '直接输出地道粤语书面字与标点，38 MB 轻量占地，大幅优于通用中文模型听粤语的表现',
    cons: '仅识别粤语（普通话直播仍自动优先 X-ASR / Paraformer）',
  ),
  'tinyasr-en-es-it-pt': CuratedOfflineModelGuide(
    badge: 'TinyASR 西/意/葡 · 31MB',
    roleSummary: 'Telegram TinyASR v10 英 / 西 / 意 / 葡 4 语轻量化包（Apache-2.0）',
    measuredStats: '体积 31 MB · 实测 RTF 0.008–0.016 · 内存 ~96 MB',
    pros: '手机端仅 31 MB 即可流畅识别西/意/葡语直播，无需下载 641 MB 桌面 Parakeet v3',
    cons: '纯英文优先 Peel Listen 1 或 Parakeet 110M',
  ),
  'tinyasr-fr-de': CuratedOfflineModelGuide(
    badge: 'TinyASR 法/德 · 31MB',
    roleSummary: 'Telegram TinyASR v10 法语 / 德语轻量化专精包（Apache-2.0）',
    measuredStats: '体积 31 MB · 实测 RTF < 0.02 · 内存 ~96 MB',
    pros: '31 MB 覆盖法语与德语直播听写，支持原生标点与热词',
    cons: '仅识别法语与德语',
  ),
  'tinyasr-en-ru-uk': CuratedOfflineModelGuide(
    badge: 'TinyASR 俄/乌 · 32MB',
    roleSummary: 'Telegram TinyASR v10 英 / 俄 / 乌克兰语轻量化包（Apache-2.0）',
    measuredStats: '体积 32 MB · 实测 RTF < 0.02 · 内存 ~96 MB',
    pros: '32 MB 支持西里尔字母俄/乌语直播与热词增强',
    cons: '纯英文优先 Peel Listen 1 或 Parakeet 110M',
  ),
  'tinyasr-th-lo': CuratedOfflineModelGuide(
    badge: 'TinyASR 泰/老挝 · 35MB',
    roleSummary: 'Telegram TinyASR v10 泰语 / 老挝语轻量化专精包（Apache-2.0）',
    measuredStats: '体积 35 MB · 实测 RTF < 0.02 · 内存 ~96 MB',
    pros: '35 MB 轻量替代 239 MB Dolphin 覆盖泰语/老挝语直播',
    cons: '仅识别泰语与老挝语',
  ),
  'tinyasr-vi': CuratedOfflineModelGuide(
    badge: 'TinyASR 越南语 · 35MB',
    roleSummary: 'Telegram TinyASR v10 越南语轻量化专精包（Apache-2.0）',
    measuredStats: '体积 35 MB · 实测 RTF < 0.02 · 内存 ~96 MB',
    pros: '35 MB 轻量高准确率越南语听写，自带声调符号与标点',
    cons: '仅识别越南语',
  ),
  'tinyasr-ar': CuratedOfflineModelGuide(
    badge: 'TinyASR 阿语 · 30MB',
    roleSummary: 'Telegram TinyASR v10 阿拉伯语轻量化专精包（Apache-2.0）',
    measuredStats: '体积 30 MB · 实测 RTF < 0.02 · 内存 ~96 MB',
    pros: '30 MB 轻量覆盖阿拉伯语直播',
    cons: '仅识别阿拉伯语',
  ),
  'tinyasr-id-ms': CuratedOfflineModelGuide(
    badge: 'TinyASR 印尼/马来 · 30MB',
    roleSummary: 'Telegram TinyASR v10 印尼语 / 马来语轻量化专精包（Apache-2.0）',
    measuredStats: '体积 30 MB · 实测 RTF < 0.02 · 内存 ~96 MB',
    pros: '30 MB 覆盖东南亚印尼语与马来语直播',
    cons: '仅识别印尼语与马来语',
  ),
  'tinyasr-hi-mr-ur': CuratedOfflineModelGuide(
    badge: 'TinyASR 印地/乌尔都 · 30MB',
    roleSummary: 'Telegram TinyASR v10 印地语 / 马拉地语 / 乌尔都语轻量化包（Apache-2.0）',
    measuredStats: '体积 30 MB · 实测 RTF < 0.02 · 内存 ~96 MB',
    pros: '30 MB 轻量覆盖南亚三大主流语种直播',
    cons: '仅识别印地/马拉地/乌尔都语',
  ),
  'hy-mt3-1.8b-q4km': CuratedOfflineModelGuide(
    badge: '默认旗舰 · 102 语',
    roleSummary: '腾讯混元 Hy-MT3 1.8B 新一代端侧神经翻译大模型（Apache-2.0 · 102 语种 · 术语/上下文干预）',
    measuredStats: '体积 1.26 GB · 实测首字 286–500 ms · mmap 内存 ~140 MB · 最低 RAM ≥8 GB',
    pros: '全球通用 Apache-2.0 协议，纯汉字日语词（大丈夫/真面目/勉強）、电竞比分与黑话大幅领先；支持 Android/Windows/Linux 内置零配置运行与魔搭高速直连',
    cons: '需约 1.26 GB 磁盘空间与 ≥8 GB 系统内存（macOS 优先 Apple 系统翻译或接本地 llama-server）',
  ),
};

/// Returns platform-calibrated desktop Ollama / llama-server commands for Hy-MT3 7B & 30B-A3B.
({String ollama7b, String llamaServer7b, String llamaServer30b, String lanShare, String accelNote})
desktopHyMtCommandsForClient(OfflineClientFormFactor client) => switch (client) {
  OfflineClientFormFactor.macos => (
    ollama7b: 'ollama run hf.co/tencent/Hy-MT3-7B-GGUF:Q4_K_M',
    llamaServer7b: 'llama-server --jinja -m Hy-MT3-7B-Q4_K_M.gguf --port 8080 -ngl 99 -c 4096',
    llamaServer30b: 'llama-server --jinja -m Hy-MT3-30B-A3B-Q4_K_M.gguf --port 8080 -ngl 99 -c 4096',
    lanShare: 'OLLAMA_HOST=0.0.0.0 ollama serve  # 同 WiFi 手机/iPad/TV 直连',
    accelNote: 'macOS Apple Silicon 支持系统原生 Apple 翻译，也可 Metal 全层卸载 7B（≥16G）或 30B-A3B MoE（≥32G）',
  ),
  OfflineClientFormFactor.linux => (
    ollama7b: 'ollama run hf.co/tencent/Hy-MT3-7B-GGUF:Q4_K_M',
    llamaServer7b: 'llama-server --jinja -m Hy-MT3-7B-Q4_K_M.gguf --host 0.0.0.0 --port 8080 -ngl 99 -c 4096',
    llamaServer30b: 'llama-server --jinja -m Hy-MT3-30B-A3B-Q4_K_M.gguf --host 0.0.0.0 --port 8080 -ngl 99 -c 4096',
    lanShare: 'OLLAMA_HOST=0.0.0.0:11434 ollama serve  # Ubuntu/Arch/HomeLab 全屋共享',
    accelNote: 'Linux 支持内置 Hy-MT3-1.8B 开箱即用；独显 CUDA/ROCm/Vulkan 可经 llama-server --jinja 跑 7B / 30B-A3B',
  ),
  _ => (
    ollama7b: 'ollama run hf.co/tencent/Hy-MT3-7B-GGUF:Q4_K_M',
    llamaServer7b: 'llama-server.exe --jinja -m Hy-MT3-7B-Q4_K_M.gguf --host 0.0.0.0 --port 8080 -ngl 99 -c 4096',
    llamaServer30b: 'llama-server.exe --jinja -m Hy-MT3-30B-A3B-Q4_K_M.gguf --host 0.0.0.0 --port 8080 -ngl 99 -c 4096',
    lanShare: 'set OLLAMA_HOST=0.0.0.0 && ollama serve  # 放行防火墙后手机/平板/电视直连',
    accelNote: 'Windows 支持内置 Hy-MT3-1.8B 开箱即用；独显 ≥6G 显存可跑 Hy-MT3-7B，≥22G 显存可跑 30B-A3B MoE',
  ),
};
