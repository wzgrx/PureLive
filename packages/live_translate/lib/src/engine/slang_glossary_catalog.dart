import 'package:live_translate/src/contracts/translation_enums_and_catalog.dart';
import 'package:live_translate/src/engine/glossary_resolver.dart';
import 'package:meta/meta.dart';

/// Curated built-in live-streaming slang & terminology pack categories.
enum SlangPackCategory {
  /// Twitch / YouTube / Kick general livestream & danmaku slang.
  twitchGeneral('twitch_general', '直播通用与弹幕黑话', 'Twitch / YouTube 通用口语、弹幕表情词与互动黑话'),

  /// FPS / tactical shooters / extraction & survival games (CS2, Valorant, Apex, Tarkov, Rust).
  fpsSurvival('fps_survival', 'FPS 射击与生存掠夺', 'CS2 / 瓦罗兰特 / Apex / 塔科夫 / Rust 战术报点与抄家黑话'),

  /// MOBA & competitive esports casting (LoL, Dota 2, Overwatch).
  mobaEsports('moba_esports', 'MOBA 与电竞赛事', '英雄联盟 / Dota2 / 赛事解说高频术语与对线黑话'),

  /// Japanese VTuber / Hololive / Nijisanji / Twitch JP / niconico slang.
  vtuberJa('vtuber_ja', 'VTuber 与日语直播', '日语虚拟主播、歌回、杂谈、niconico 与弹幕黑话'),

  /// Korean CHZZK / SOOP / Twitch KR / LCK livestream slang.
  koreanStream('korean_stream', '韩语直播与 LCK', 'CHZZK / SOOP / 韩国游戏主播高频缩略词与黑话'),

  /// Speedrun (RTA), coding, music & variety livestream jargon.
  speedrunTech('speedrun_tech', '速通 RTA 与综合直播', 'RTA 速通、编程直播与综合杂谈常用术语'),

  /// Unicode emojis, ASCII kaomoji, 7TV/BTTV/Twitch emotes & special stream symbols.
  emoteSymbols('emote_symbols', '表情、颜文字与特殊符号', 'Unicode Emoji、颜文字、7TV/BTTV 表情词与直播特殊符号');

  new(this.id, this.label, this.description);

  /// Stable serialized identifier.
  final String id;

  /// Human-readable Chinese label.
  final String label;

  /// Short description shown in the Glossary & Slang manager UI.
  final String description;

  /// All built-in category IDs enabled by default.
  static const List<String> defaultEnabledIds = [
    'twitch_general',
    'fps_survival',
    'moba_esports',
    'vtuber_ja',
    'korean_stream',
    'speedrun_tech',
    'emote_symbols',
  ];

  /// Looks up a category by serialized [id], returning null if unknown.
  static SlangPackCategory? byId(String id) {
    for (final c in values) {
      if (c.id == id) return c;
    }
    return null;
  }
}

/// One curated entry in [BuiltInSlangCatalog].
@immutable
final class BuiltInSlangEntry {
  /// Creates an immutable built-in slang entry.
  const new({
    required this.sourceTerm,
    required this.targetTerm,
    required this.sourceLanguage,
    required this.category,
    this.targetLanguage = 'zh-CN',
    this.wholeWord = true,
    this.exactMessageOnly = false,
    this.caseSensitive = false,
  });

  /// Original slang term or phrase.
  final String sourceTerm;

  /// Natural Chinese equivalent used by live-streaming communities.
  final String targetTerm;

  /// Source language code (`en`, `ja`, `ko`, `auto`).
  final String sourceLanguage;

  /// Target language code (`zh-CN`).
  final String targetLanguage;

  /// Category pack owning this entry.
  final SlangPackCategory category;

  /// Whether ASCII/Latin tokens require word boundaries (prevents substring corruption).
  final bool wholeWord;

  /// When true, applies only when the entire short message matches (e.g. single-letter `W`, `L`, `F`).
  final bool exactMessageOnly;

  /// When true, matches exact casing (e.g. English uppercase `W` vs Japanese lowercase `w`).
  final bool caseSensitive;

  /// Converts to a synthetic global [GlossaryEntry] for unified UI display or override.
  GlossaryEntry toGlossaryEntry() => GlossaryEntry(
    id: 'builtin:${category.id}:$sourceLanguage:${caseSensitive ? sourceTerm : sourceTerm.toLowerCase()}',
    sourceTerm: sourceTerm,
    targetTerm: targetTerm,
    sourceLanguage: sourceLanguage,
    targetLanguage: targetLanguage,
    caseSensitive: caseSensitive,
  );
}

/// Curated 350+ entry community-researched live-streaming, esports, FPS, MOBA,
/// VTuber (JP), Korean (CHZZK/SOOP), and speedrun slang conversion catalog.
abstract final class BuiltInSlangCatalog {
  /// All curated built-in entries across all 6 categories.
  static const List<BuiltInSlangEntry> all = [
    // ==================== 1. Twitch & General Live Streaming ====================
    BuiltInSlangEntry(
      sourceTerm: 'pull up your stream',
      targetTerm: '打开你的直播间',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'on stream',
      targetTerm: '在直播里',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'off stream',
      targetTerm: '下播后',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'start stream',
      targetTerm: '开播',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'end stream',
      targetTerm: '下播',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'live stream',
      targetTerm: '直播',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'livestream',
      targetTerm: '直播',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'to stream',
      targetTerm: '去直播',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'is streaming',
      targetTerm: '正在直播',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'your stream',
      targetTerm: '你的直播间',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'the stream',
      targetTerm: '直播间',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'stream sniping',
      targetTerm: '窥屏狙击',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'stream sniper',
      targetTerm: '窥屏狙击手',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'stream delay',
      targetTerm: '直播延迟',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'streamer',
      targetTerm: '主播',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'vod review',
      targetTerm: '复盘录播',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'vod',
      targetTerm: '录播',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'clip it',
      targetTerm: '快切片',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'clip that',
      targetTerm: '快切片',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'clipper',
      targetTerm: '切片师',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'subathon',
      targetTerm: '订阅耐久直播',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'gifted sub',
      targetTerm: '赠送订阅',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'prime sub',
      targetTerm: '会员订阅',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'superchat',
      targetTerm: '醒目留言',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'super chat',
      targetTerm: '醒目留言',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'dono',
      targetTerm: '打赏',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'tts',
      targetTerm: '语音播报',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'lurker',
      targetTerm: '潜水观众',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'lurking',
      targetTerm: '挂机潜水',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'backseating',
      targetTerm: '弹幕指导',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'backseat gaming',
      targetTerm: '云玩家指点',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'backseat',
      targetTerm: '指手画脚',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'copypasta',
      targetTerm: '复制梗文',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'emotes only',
      targetTerm: '仅表情模式',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'slow mode',
      targetTerm: '慢速模式',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'perma ban',
      targetTerm: '永封',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'permaban',
      targetTerm: '永封',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'timed out',
      targetTerm: '被禁言了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'mods',
      targetTerm: '房管',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'no cap',
      targetTerm: '不骗你',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'for real',
      targetTerm: '说真的',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'locked in',
      targetTerm: '全神贯注',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'lock in',
      targetTerm: '认真起来',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'we are so back',
      targetTerm: '我们回来了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'it is so over',
      targetTerm: '彻底寄了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: "it's so over",
      targetTerm: '彻底寄了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'let him cook',
      targetTerm: '让他发挥',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'who let him cook',
      targetTerm: '谁让他这么玩的',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'you are cooked',
      targetTerm: '你完蛋了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: "you're cooked",
      targetTerm: '你完蛋了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'we are cooked',
      targetTerm: '我们寄了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'cooked',
      targetTerm: '完蛋了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'nah',
      targetTerm: '算了吧',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'nahh',
      targetTerm: '算了吧',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'stfu',
      targetTerm: '闭嘴',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'mogged',
      targetTerm: '完爆',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'yoink',
      targetTerm: '顺手拿走',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'yoinked',
      targetTerm: '顺走了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'slop',
      targetTerm: '流水线烂活',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: '7Cinema',
      targetTerm: '电影级名场面',
      sourceLanguage: 'en',
      category: SlangPackCategory.emoteSymbols,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'notCinema',
      targetTerm: '不够炸裂',
      sourceLanguage: 'en',
      category: SlangPackCategory.emoteSymbols,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'type beat',
      targetTerm: '风格节拍',
      sourceLanguage: 'en',
      category: SlangPackCategory.speedrunTech,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'washed up',
      targetTerm: '捞了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'washed',
      targetTerm: '菜了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'lowkey',
      targetTerm: '说实话',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'highkey',
      targetTerm: '非常明显',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'ngl',
      targetTerm: '说实话',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'tbh',
      targetTerm: '老实说',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'imo',
      targetTerm: '我觉得',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'frfr',
      targetTerm: '真的太真了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'fr',
      targetTerm: '真的',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'idk',
      targetTerm: '我不知道',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'idc',
      targetTerm: '我不在乎',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'nvm',
      targetTerm: '算了没事',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'brb',
      targetTerm: '马上回来',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'afk',
      targetTerm: '暂离挂机',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'copium',
      targetTerm: '自我安慰',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'hopium',
      targetTerm: '盲目乐观',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'malding',
      targetTerm: '气到红温',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'mald',
      targetTerm: '红温破防',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'salty',
      targetTerm: '破防了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'tilted',
      targetTerm: '心态崩了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'jebaited',
      targetTerm: '被钓鱼了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'baited',
      targetTerm: '被骗了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'pepega',
      targetTerm: '智商下线',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'gigachad',
      targetTerm: '真男人',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'based',
      targetTerm: '说得太对了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'cringe',
      targetTerm: '太尴尬了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'yikes',
      targetTerm: '尬住了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'oof',
      targetTerm: '蚌埠住了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'bruh',
      targetTerm: '不是吧兄弟',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'bro',
      targetTerm: '兄弟',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'homie',
      targetTerm: '好兄弟',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'puss',
      targetTerm: '怂包',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'sus',
      targetTerm: '可疑',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'goat',
      targetTerm: '史上最强',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'goated',
      targetTerm: '封神了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'insane',
      targetTerm: '太离谱了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'unhinged',
      targetTerm: '抽象发癫',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'delulu',
      targetTerm: '做白日梦',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'glazing',
      targetTerm: '狂吹捧',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'aura',
      targetTerm: '气场',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'kekw',
      targetTerm: '爆笑 (KEKW)',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'kekl',
      targetTerm: '爆笑 (KEKL)',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'lulw',
      targetTerm: '哈哈大笑 (LULW)',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'omegalul',
      targetTerm: '笑喷了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'pogchamp',
      targetTerm: '太秀了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'poggers',
      targetTerm: '太强了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'pogu',
      targetTerm: '牛啊',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'pog',
      targetTerm: '太秀了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'monkas',
      targetTerm: '紧张冒汗',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'monkaw',
      targetTerm: '大难临头',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'sadge',
      targetTerm: '难过了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'feelsbadman',
      targetTerm: '真难受',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'feelsgoodman',
      targetTerm: '太舒服了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'kappa',
      targetTerm: '狗头反讽',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'icant',
      targetTerm: '笑到不行',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'catjam',
      targetTerm: '摇头晃脑',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'prayge',
      targetTerm: '祈祷中',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'clueless',
      targetTerm: '毫不知情',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'aware',
      targetTerm: '细思极恐',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'pausechamp',
      targetTerm: '屏息等待',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'modcheck',
      targetTerm: '人呢',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'ez clap',
      targetTerm: '轻松拿下',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'lmao',
      targetTerm: '笑死',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'lmfao',
      targetTerm: '笑死我了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'lol',
      targetTerm: '哈哈',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'xd',
      targetTerm: '哈哈哈',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'W',
      targetTerm: '漂亮 (W)',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
      exactMessageOnly: true,
      caseSensitive: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'l',
      targetTerm: '寄了 (L)',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'f',
      targetTerm: '致敬 (F)',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'o7',
      targetTerm: '敬礼 (o7)',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'rip',
      targetTerm: '寄了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'ty',
      targetTerm: '谢谢',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'tysm',
      targetTerm: '太感谢了',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'thx',
      targetTerm: '谢谢',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'omg',
      targetTerm: '天哪',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'wtf',
      targetTerm: '什么鬼',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'glhf',
      targetTerm: '祝好运玩得开心',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'lets go',
      targetTerm: '冲啊',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: "let's go",
      targetTerm: '冲啊',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'cap',
      targetTerm: '瞎说',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'nice',
      targetTerm: '漂亮',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
      exactMessageOnly: true,
    ),

    // ==================== 2. FPS, Extraction & Survival Gaming ====================
    BuiltInSlangEntry(
      sourceTerm: 'solo player',
      targetTerm: '单排玩家',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'duo queue',
      targetTerm: '双排',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'solo queue',
      targetTerm: '单排',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'third party',
      targetTerm: '劝架偷袭',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'third-party',
      targetTerm: '劝架偷袭',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'wipe hype',
      targetTerm: '删档狂欢',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'squad wipe',
      targetTerm: '灭队',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'team wipe',
      targetTerm: '团灭',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'offline raid',
      targetTerm: '离线抄家',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'online raid',
      targetTerm: '在线抄家',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'raiding',
      targetTerm: '抄家',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'eco round',
      targetTerm: '经济局',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'force buy',
      targetTerm: '强起局',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'full buy',
      targetTerm: '全枪全弹',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'pistol round',
      targetTerm: '手枪局',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'dry peek',
      targetTerm: '干拉对枪',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'wide peek',
      targetTerm: '大拉身位',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'jiggle peek',
      targetTerm: '小身位晃骗',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'one tap',
      targetTerm: '一枪爆头',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'headshot',
      targetTerm: '爆头',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'wallbang',
      targetTerm: '穿墙击杀',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'prefire',
      targetTerm: '提前枪',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'whiffed',
      targetTerm: '马枪了',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'whiff',
      targetTerm: '马枪',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'clutch or kick',
      targetTerm: '残局不赢就踢',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'clutched',
      targetTerm: '残局翻盘了',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'clutch',
      targetTerm: '残局翻盘',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'one shot',
      targetTerm: '大残一枪死',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: '1 hp',
      targetTerm: '一丝血',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: '1hp',
      targetTerm: '一丝血',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'cracked',
      targetTerm: '破甲大残',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'aimbot',
      targetTerm: '自瞄外挂',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'wallhack',
      targetTerm: '透视外挂',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'cheater',
      targetTerm: '挂哥',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'camper',
      targetTerm: '老六蹲逼',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'camping',
      targetTerm: '蹲点阴人',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'ratting',
      targetTerm: '当老六阴人',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'scav',
      targetTerm: 'AI拾荒者',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'extract camp',
      targetTerm: '蹲撤离点',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'extraction',
      targetTerm: '撤离点',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'loot goblin',
      targetTerm: '舔包狂魔',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'looting',
      targetTerm: '舔包搜物资',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'loot',
      targetTerm: '物资装备',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'molly',
      targetTerm: '燃烧瓶',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'flashbang',
      targetTerm: '闪光弹',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'comms',
      targetTerm: '语音报点',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'flanking',
      targetTerm: '绕后偷袭',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'flank',
      targetTerm: '绕后',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'respawn',
      targetTerm: '复活',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'spawn camp',
      targetTerm: '堵复活点',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'desync',
      targetTerm: '网络不同步',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'hitbox',
      targetTerm: '受击判定框',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'recoil',
      targetTerm: '后坐力',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'frag',
      targetTerm: '击杀',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'ace',
      targetTerm: '五杀团灭',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'nt',
      targetTerm: '尽力了 (NT)',
      sourceLanguage: 'en',
      category: SlangPackCategory.fpsSurvival,
      exactMessageOnly: true,
    ),

    // ==================== 3. MOBA & Competitive Esports ====================
    BuiltInSlangEntry(
      sourceTerm: 'pro player',
      targetTerm: '职业选手',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'ggwp',
      targetTerm: '打得漂亮 (GGWP)',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'gg',
      targetTerm: '打得好 (GG)',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'ez',
      targetTerm: '太轻松了 (EZ)',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'wp',
      targetTerm: '漂亮操作 (WP)',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'diff',
      targetTerm: '对位差距',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'jungle diff',
      targetTerm: '打野差距',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'mid diff',
      targetTerm: '中单差距',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'top diff',
      targetTerm: '上单差距',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'bot diff',
      targetTerm: '下路差距',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'inting',
      targetTerm: '故意送人头',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'inted',
      targetTerm: '送了',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'griefing',
      targetTerm: '演队友搞心态',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'griefer',
      targetTerm: '演员',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'trolling',
      targetTerm: '整蛊搞事',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'throwing',
      targetTerm: '优势白给',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'threw the game',
      targetTerm: '把好局送没了',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'choked',
      targetTerm: '关键时刻掉链子了',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'smurfing',
      targetTerm: '开小号炸鱼',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'smurf',
      targetTerm: '炸鱼小号',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'tryharding',
      targetTerm: '汗流浃背认真打',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'tryhard',
      targetTerm: '认真哥',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'hard carry',
      targetTerm: '一个人带飞',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'carried',
      targetTerm: '带飞了',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'overpowered',
      targetTerm: '数值超模',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'nerfed',
      targetTerm: '被削弱了',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'nerf',
      targetTerm: '削弱',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'buffed',
      targetTerm: '被加强了',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'buff',
      targetTerm: '加强',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'meta',
      targetTerm: '版本答案',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'ganked',
      targetTerm: '被抓死了',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'gank',
      targetTerm: '抓人游走',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'teamfight',
      targetTerm: '团战',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'split push',
      targetTerm: '单带推塔',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'backdoor',
      targetTerm: '偷家',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'cooldown',
      targetTerm: '技能冷却',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'ff15',
      targetTerm: '15分钟投降',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'elo hell',
      targetTerm: '地狱分段',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'one trick',
      targetTerm: '绝活哥',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'otp',
      targetTerm: '绝活哥',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'macro',
      targetTerm: '运营意识',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'micro',
      targetTerm: '微操细节',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'jungler',
      targetTerm: '打野',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'baron',
      targetTerm: '大龙',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'pentakill',
      targetTerm: '五杀',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'ult',
      targetTerm: '大招',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'aggro',
      targetTerm: '仇恨值',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'aoe',
      targetTerm: '范围伤害',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'dps',
      targetTerm: '秒伤输出',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'cc',
      targetTerm: '控制技能',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
      exactMessageOnly: true,
    ),

    // ==================== 4. VTuber & Japanese Live Streaming ====================
    BuiltInSlangEntry(
      sourceTerm: 'てぇてぇ',
      targetTerm: '太甜了贴贴',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'てえてえ',
      targetTerm: '太甜了贴贴',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'スパチャ',
      targetTerm: '醒目留言(SC)',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '赤スパ',
      targetTerm: '红SC',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '切り抜き',
      targetTerm: '切片',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'アーカイブ',
      targetTerm: '录播回放',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '配信',
      targetTerm: '直播',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '歌枠',
      targetTerm: '歌回',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '雑談',
      targetTerm: '杂谈回',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '凸待ち',
      targetTerm: '连麦待机',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'コラボ',
      targetTerm: '联动',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '耐久',
      targetTerm: '耐久直播',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '案件',
      targetTerm: '商单恰饭',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '初見です',
      targetTerm: '初次来看直播',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '初見',
      targetTerm: '新观众',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '待機',
      targetTerm: '待机等开播',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'おつかれさま',
      targetTerm: '辛苦了',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'おつかれ',
      targetTerm: '辛苦了',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'おつ',
      targetTerm: '辛苦了',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: '神回',
      targetTerm: '神回名场面',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '放送事故',
      targetTerm: '直播事故',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'ガチ恋',
      targetTerm: '真爱粉',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '推し',
      targetTerm: '本命推',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '助かる',
      targetTerm: '救大命了',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'ナイス',
      targetTerm: '漂亮',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'ドンマイ',
      targetTerm: '没事别在意',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'キャリー',
      targetTerm: '带飞',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'トロール',
      targetTerm: '演员搞事',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '戦犯',
      targetTerm: '背锅战犯',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'えぐい',
      targetTerm: '太猛了',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'やばい',
      targetTerm: '太离谱了',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'ヤバい',
      targetTerm: '太离谱了',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'まじか',
      targetTerm: '真的假的',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'あかん',
      targetTerm: '不行了',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'まじ',
      targetTerm: '真的',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '神すぎる',
      targetTerm: '太神了',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'グラボ',
      targetTerm: '显卡',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'エグい',
      targetTerm: '太猛了',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'それな',
      targetTerm: '确实是这样',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'わかる',
      targetTerm: '太懂了',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: '草',
      targetTerm: '哈哈',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: '大草原',
      targetTerm: '笑死一片',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'w',
      targetTerm: '笑',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      exactMessageOnly: true,
      caseSensitive: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'ww',
      targetTerm: '哈哈',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      exactMessageOnly: true,
      caseSensitive: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'www',
      targetTerm: '哈哈哈',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'wwww',
      targetTerm: '哈哈哈哈',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: '8888',
      targetTerm: '鼓掌 8888',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: '888888',
      targetTerm: '热烈鼓掌',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'すごい',
      targetTerm: '太厉害了',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'かわいい',
      targetTerm: '好可爱',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'おめでとう',
      targetTerm: '恭喜',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'ありがとう',
      targetTerm: '谢谢',
      sourceLanguage: 'ja',
      category: SlangPackCategory.vtuberJa,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'seiso',
      targetTerm: '清楚人设',
      sourceLanguage: 'en',
      category: SlangPackCategory.vtuberJa,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'oshi',
      targetTerm: '本命推',
      sourceLanguage: 'en',
      category: SlangPackCategory.vtuberJa,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'zatsudan',
      targetTerm: '杂谈回',
      sourceLanguage: 'en',
      category: SlangPackCategory.vtuberJa,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'collab',
      targetTerm: '联动',
      sourceLanguage: 'en',
      category: SlangPackCategory.vtuberJa,
    ),

    // ==================== 5. Korean Live Streaming (CHZZK / SOOP / LCK) ====================
    BuiltInSlangEntry(
      sourceTerm: '폼 미쳤다',
      targetTerm: '状态拉满了',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '실화냐',
      targetTerm: '真的假的',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '레전드',
      targetTerm: '传奇名场面',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '억까',
      targetTerm: '强行针对太倒霉',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '물타기',
      targetTerm: '带节奏',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '도네',
      targetTerm: '打赏',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '방종',
      targetTerm: '下播',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '방제',
      targetTerm: '直播间标题',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '합방',
      targetTerm: '联动合播',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '야방',
      targetTerm: '户外直播',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '시청자',
      targetTerm: '水友观众',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '매니저',
      targetTerm: '房管',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '캐리',
      targetTerm: '带飞',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '트롤',
      targetTerm: '演员坑队友',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '대박',
      targetTerm: '太牛了',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '나이스',
      targetTerm: '漂亮',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '미쳤다',
      targetTerm: '太离谱了',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '개웃기네',
      targetTerm: '笑死我了',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '개웃김',
      targetTerm: '太好笑了',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '개쩔어',
      targetTerm: '太牛了',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '오바',
      targetTerm: '太夸张了',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '내복',
      targetTerm: '秋衣',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'ㄹㅇ',
      targetTerm: '确实是真的',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'ㅋㅋㅋ',
      targetTerm: '哈哈哈',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'ㅋㅋㅋㅋ',
      targetTerm: '哈哈哈哈',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'ㅎㅎㅎ',
      targetTerm: '呵呵呵',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'ㄱㄱ',
      targetTerm: '冲冲冲',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'ㄱㅇㄷ',
      targetTerm: '血赚',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'ㅇㅈ',
      targetTerm: '确实认同',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'ㄴㅇㅅ',
      targetTerm: '漂亮',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'ㅈㅈ',
      targetTerm: '打得好(GG)',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'ㅎㅇ',
      targetTerm: '哈喽',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'ㅃㅃ',
      targetTerm: '拜拜',
      sourceLanguage: 'ko',
      category: SlangPackCategory.koreanStream,
      exactMessageOnly: true,
    ),

    // ==================== 6. Speedrun (RTA), Tech & Variety ====================
    BuiltInSlangEntry(
      sourceTerm: 'world record',
      targetTerm: '世界纪录',
      sourceLanguage: 'en',
      category: SlangPackCategory.speedrunTech,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'personal best',
      targetTerm: '个人最好成绩',
      sourceLanguage: 'en',
      category: SlangPackCategory.speedrunTech,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'gold split',
      targetTerm: '单段最好成绩',
      sourceLanguage: 'en',
      category: SlangPackCategory.speedrunTech,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'softlock',
      targetTerm: '死档卡死',
      sourceLanguage: 'en',
      category: SlangPackCategory.speedrunTech,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'speedrun',
      targetTerm: '速通',
      sourceLanguage: 'en',
      category: SlangPackCategory.speedrunTech,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'any%',
      targetTerm: '任意完成度速通',
      sourceLanguage: 'en',
      category: SlangPackCategory.speedrunTech,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'rng',
      targetTerm: '随机运气',
      sourceLanguage: 'en',
      category: SlangPackCategory.speedrunTech,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'glitch',
      targetTerm: '穿模Bug技巧',
      sourceLanguage: 'en',
      category: SlangPackCategory.speedrunTech,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'pb pace',
      targetTerm: '刷新纪录节奏',
      sourceLanguage: 'en',
      category: SlangPackCategory.speedrunTech,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'vibe coding',
      targetTerm: '氛围编程',
      sourceLanguage: 'en',
      category: SlangPackCategory.speedrunTech,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'rough draft',
      targetTerm: '初步草图',
      sourceLanguage: 'en',
      category: SlangPackCategory.speedrunTech,
    ),

    // ==================== 6b. Live-Observed MOBA / Twitch Casting Expansion ====================
    BuiltInSlangEntry(
      sourceTerm: 'off-role',
      targetTerm: '非主玩位置',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'off roll',
      targetTerm: '非主玩位置',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'autofilled',
      targetTerm: '被自动补位',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'auto-filled',
      targetTerm: '被自动补位',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'gets filled',
      targetTerm: '被补位',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'just filled',
      targetTerm: '全是补位',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'feeding',
      targetTerm: '送人头',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'bouncing waves',
      targetTerm: '回推兵线',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'game quality',
      targetTerm: '对局质量',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'literal hivemind',
      targetTerm: '纯纯群体跟风',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'hivemind',
      targetTerm: '群体跟风',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: "that's fine",
      targetTerm: '没关系',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: "it's fine",
      targetTerm: '没关系',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'man utd',
      targetTerm: '曼联',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'ahri',
      targetTerm: '阿狸',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'lee sin',
      targetTerm: '盲僧',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'thresh',
      targetTerm: '锤石',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'corki',
      targetTerm: '飞机',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'viktor',
      targetTerm: '维克托',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'malignance',
      targetTerm: '残疫',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'lich bane',
      targetTerm: '巫妖之祸',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'chall',
      targetTerm: '王者段位',
      sourceLanguage: 'en',
      category: SlangPackCategory.mobaEsports,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'unc',
      targetTerm: '老登',
      sourceLanguage: 'en',
      category: SlangPackCategory.twitchGeneral,
    ),

    // ==================== 7. Unicode Emoji, Kaomoji, 7TV/BTTV Emotes & Symbols ====================
    BuiltInSlangEntry(
      sourceTerm: '💀',
      targetTerm: '笑死/寄了',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '☠️',
      targetTerm: '寄了',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '🔥',
      targetTerm: '太燃了',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '🤡',
      targetTerm: '小丑',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '🧢',
      targetTerm: '吹牛',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '🐐',
      targetTerm: '史上最强(GOAT)',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '😭',
      targetTerm: '笑哭了',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '🫡',
      targetTerm: '致敬',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '👀',
      targetTerm: '吃瓜围观',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '💯',
      targetTerm: '满分认同',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '🙏',
      targetTerm: '求求了',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '👏',
      targetTerm: '鼓掌',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '❤️',
      targetTerm: '比心',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '💔',
      targetTerm: '心碎了',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '🤯',
      targetTerm: '大脑过载',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '🥶',
      targetTerm: '太冷酷了',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '🍿',
      targetTerm: '吃瓜看戏',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '💩',
      targetTerm: '一坨',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'o7',
      targetTerm: '致敬',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'D:',
      targetTerm: '震惊',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '<3',
      targetTerm: '比心',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '</3',
      targetTerm: '心碎',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: ':tf:',
      targetTerm: '搞事整活',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'T_T',
      targetTerm: '哭了',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'QwQ',
      targetTerm: '委屈',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'orz',
      targetTerm: '五体投地',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
    ),
    BuiltInSlangEntry(
      sourceTerm: r'¯\_(ツ)_/¯',
      targetTerm: '摊手无奈',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '+2',
      targetTerm: '好梗+2',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
      wholeWord: false,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: '-2',
      targetTerm: '烂梗-2',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
      wholeWord: false,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: '10/10',
      targetTerm: '满分',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '0/10',
      targetTerm: '零分',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
      wholeWord: false,
    ),
    BuiltInSlangEntry(
      sourceTerm: '5Head',
      targetTerm: '智商拉满',
      sourceLanguage: 'en',
      category: SlangPackCategory.emoteSymbols,
    ),
    BuiltInSlangEntry(
      sourceTerm: '4Head',
      targetTerm: '摊手就这',
      sourceLanguage: 'en',
      category: SlangPackCategory.emoteSymbols,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'xdd',
      targetTerm: '抽象偷笑',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'qxdd',
      targetTerm: '狂喜偷笑',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'xdding',
      targetTerm: '疯狂偷笑',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'kapp',
      targetTerm: '狗头反讽',
      sourceLanguage: 'en',
      category: SlangPackCategory.emoteSymbols,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'monkalaugh',
      targetTerm: '笑里藏刀',
      sourceLanguage: 'en',
      category: SlangPackCategory.emoteSymbols,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'schizo',
      targetTerm: '发癫幻觉',
      sourceLanguage: 'en',
      category: SlangPackCategory.emoteSymbols,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'aboba',
      targetTerm: '呆滞蛙',
      sourceLanguage: 'auto',
      category: SlangPackCategory.emoteSymbols,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'lo',
      targetTerm: '爆笑',
      sourceLanguage: 'en',
      category: SlangPackCategory.emoteSymbols,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'peepohappy',
      targetTerm: '开心蛙',
      sourceLanguage: 'en',
      category: SlangPackCategory.emoteSymbols,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'peeposad',
      targetTerm: '难过蛙',
      sourceLanguage: 'en',
      category: SlangPackCategory.emoteSymbols,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'feelsstrongman',
      targetTerm: '感动落泪',
      sourceLanguage: 'en',
      category: SlangPackCategory.emoteSymbols,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'nodders',
      targetTerm: '狂点头',
      sourceLanguage: 'en',
      category: SlangPackCategory.emoteSymbols,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'nopers',
      targetTerm: '疯狂摇头',
      sourceLanguage: 'en',
      category: SlangPackCategory.emoteSymbols,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'smoge',
      targetTerm: '抽烟装酷',
      sourceLanguage: 'en',
      category: SlangPackCategory.emoteSymbols,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'absolute cinema',
      targetTerm: '绝对电影级',
      sourceLanguage: 'en',
      category: SlangPackCategory.emoteSymbols,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'cinema',
      targetTerm: '电影级名场面',
      sourceLanguage: 'en',
      category: SlangPackCategory.emoteSymbols,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'caught',
      targetTerm: '抓个正着',
      sourceLanguage: 'en',
      category: SlangPackCategory.emoteSymbols,
      exactMessageOnly: true,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'aintnoway',
      targetTerm: '绝不可能',
      sourceLanguage: 'en',
      category: SlangPackCategory.emoteSymbols,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'bedge',
      targetTerm: '困了睡觉',
      sourceLanguage: 'en',
      category: SlangPackCategory.emoteSymbols,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'madge',
      targetTerm: '生气蛙',
      sourceLanguage: 'en',
      category: SlangPackCategory.emoteSymbols,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'okayge',
      targetTerm: '行吧',
      sourceLanguage: 'en',
      category: SlangPackCategory.emoteSymbols,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'pepew',
      targetTerm: '痛苦面具',
      sourceLanguage: 'en',
      category: SlangPackCategory.emoteSymbols,
    ),
    BuiltInSlangEntry(
      sourceTerm: 'wicked',
      targetTerm: '帅呆了',
      sourceLanguage: 'en',
      category: SlangPackCategory.emoteSymbols,
      exactMessageOnly: true,
    ),
  ];

  /// Returns entries belonging to [category].
  static List<BuiltInSlangEntry> forCategory(SlangPackCategory category) => [
    for (final e in all)
      if (e.category == category) e,
  ];

  /// Counts entries per category for UI badges.
  static int countForCategory(SlangPackCategory category) {
    var count = 0;
    for (final e in all) {
      if (e.category == category) count++;
    }
    return count;
  }

  /// Resolves active built-in entries matching [enabledCategoryIds], [sourceLanguage],
  /// and [targetLanguage] (sorted longest-term-first).
  static List<BuiltInSlangEntry> resolveEnabled({
    required Iterable<String> enabledCategoryIds,
    required String sourceLanguage,
    required String targetLanguage,
    bool includeExactOnly = true,
  }) {
    final normTarget = targetLanguage.trim().toLowerCase();
    if (!normTarget.startsWith('zh')) return const [];
    final enabled = enabledCategoryIds.toSet();
    if (enabled.isEmpty) return const [];
    final normSource = sourceLanguage.trim().toLowerCase().split(RegExp('[-_]')).first;
    final list = <BuiltInSlangEntry>[];
    for (final e in all) {
      if (!enabled.contains(e.category.id)) continue;
      if (!includeExactOnly && e.exactMessageOnly) continue;
      if (normSource.isNotEmpty &&
          normSource != 'auto' &&
          e.sourceLanguage != 'auto' &&
          e.sourceLanguage != normSource) {
        continue;
      }
      list.add(e);
    }
    list.sort((a, b) => b.sourceTerm.length.compareTo(a.sourceTerm.length));
    return list;
  }
}

/// Result of masking glossary/slang terms before neural machine translation.
@immutable
final class ProtectedTranslationInput {
  /// Creates a masked input bundle.
  const new({required this.maskedText, required this.tokens, required this.matchedTerms});

  /// Input text with matched glossary/slang terms replaced by NMT-safe numeric tokens.
  final String maskedText;

  /// Map of opaque numeric token (`7731001`) -> target term translation.
  final Map<String, String> tokens;

  /// Human-readable matched pairs (`source -> target`) for preview / telemetry.
  final List<({String source, String target})> matchedTerms;

  /// Whether any glossary/slang term was protected.
  bool get hasReplacements => tokens.isNotEmpty;
}

/// Result of restoring protected glossary tokens after NMT translation.
@immutable
final class RestoredTranslationOutput {
  /// Creates a restored output record.
  const new({required this.text, required this.allTokensRestored, required this.restoredCount});

  /// Final polished translated string.
  final String text;

  /// True when every injected placeholder token survived NMT and was restored.
  final bool allTokensRestored;

  /// Count of tokens restored.
  final int restoredCount;
}

/// Unified glossary & built-in slang protection engine for both on-device ML Kit
/// (placeholder masking + post-NMT idiomatic repair), on-device HY-MT1.5, and cloud LLMs.
///
/// Supports regular whole-word terms, exact short tokens, emojis/kaomoji/7TV emotes,
/// safe regular expressions, stretched-slang collapse (`LMAOOOO`, `💀💀💀`),
/// keep-original passthrough, and automatic `@mention` / `:emote:` / camelCase emote shielding.
abstract final class GlossaryTermProtector {
  static const int _maxProtectedTermsPerSentence = 10;
  static const int _tokenBase = 7731001;
  static final RegExp _asciiWordChar = RegExp('[A-Za-z0-9_]');
  static final RegExp _katakanaChar = RegExp(r'[\u30A1-\u30FA\u30FC]');
  static final RegExp _inlineJaLaughRe = RegExp(
    r'(?<=[\u3040-\u309F\u30A0-\u30FF\u4E00-\u9FFF])(?:w{2,}|ｗ{2,})(?![A-Za-z0-9_./ｗＷ])',
    caseSensitive: false,
  );
  static final RegExp _cjkAroundSpace = RegExp(r'([\u4E00-\u9FFF])\s+([\u4E00-\u9FFF])');
  static final RegExp _trailingEllipsisOrDupSpace = RegExp(r'\s{2,}');
  static final RegExp _specialPassthroughRe = RegExp(
    r'(?<![A-Za-z0-9_])@[A-Za-z0-9_]{2,28}\b'
    r'|\[[^\[\]\s]{1,24}\]|【[^【】\s]{1,24}】|:[A-Za-z0-9_+-]{2,24}:'
    '|(?<![A-Za-z0-9_])[a-z]{2,12}[A-Z][A-Za-z0-9]{1,20}(?![A-Za-z0-9_])',
  );
  static final RegExp _emojiRunRe = RegExp(
    r'^(\p{Extended_Pictographic}[\uFE0F\u200D\u{1F3FB}-\u{1F3FF}]*)(?:\s*\1)+$',
    unicode: true,
  );
  static final RegExp _stretchedTailRe = RegExp(r'^([a-zA-Z0-9\u3131-\u314E]{1,12}?)(.)\2{2,}$');

  /// Targeted literal-NMT mistranslation repairs when translating English gaming/stream speech into Chinese.
  static const List<(String bad, String good)> _zhPostNmtFixes = [
    ('文字艾滋病寒冷', '纯纯群体跟风真无语'),
    ('艾滋病寒冷', '群体跟风真无语'),
    ('文字艾滋病', '纯纯群体跟风'),
    ('男人UTD', '曼联'),
    ('男人utd', '曼联'),
    ('这是罚款', '没关系'),
    ('拉起你的虾', '打开你的直播间'),
    ('独奏球员', '单排玩家'),
    ('独奏玩家', '单排玩家'),
    ('职业球员', '职业选手'),
    ('停止成为一个猫', '别再当怂包了'),
    ('成为一个猫', '当怂包'),
    ('甜蜜的溪流', 'Sweet开播'),
    ('拉起你的溪流', '打开你的直播间'),
    ('看你的溪流', '看你的直播'),
    ('你的溪流', '你的直播间'),
    ('在溪流上', '在直播里'),
    ('袭击是', '抄家太'),
    ('好的游戏', '打得好'),
  ];

  static String _expandRegexTemplate(String template, Match match) {
    if (!template.contains(r'$')) return template;
    return template.replaceAllMapped(RegExp(r'\$([0-9])'), (ref) {
      final idx = int.tryParse(ref.group(1)!) ?? 0;
      if (idx <= match.groupCount) return match.group(idx) ?? '';
      return ref.group(0)!;
    });
  }

  /// Generates candidate canonical forms for stretched chat tokens (`LMAOOOO` -> `lmao`,
  /// `💀💀💀` -> `💀`, `wwwwwww` -> `www`, `8888888` -> `8888`, `ㅋㅋㅋㅋㅋㅋ` -> `ㅋㅋㅋ`).
  static List<String> _stretchedLookupCandidates(String normalized) {
    final out = <String>[normalized];
    final emojiMatch = _emojiRunRe.firstMatch(normalized);
    if (emojiMatch != null) {
      final single = emojiMatch.group(1)!;
      if (single.isNotEmpty && single != normalized) out.add(single);
      final noVs = single.replaceAll('\uFE0F', '');
      if (noVs.isNotEmpty && !out.contains(noVs)) out.add(noVs);
      return out;
    }
    if (normalized.contains('\uFE0F')) {
      final noVs = normalized.replaceAll('\uFE0F', '');
      if (noVs.isNotEmpty && !out.contains(noVs)) out.add(noVs);
    }
    final stretch = _stretchedTailRe.firstMatch(normalized);
    if (stretch != null) {
      final head = stretch.group(1)!;
      final tail = stretch.group(2)!;
      for (final candidate in ['$head$tail', '$head$tail$tail', '$head$tail$tail$tail', '$head$tail$tail$tail$tail']) {
        if (candidate != normalized && !out.contains(candidate)) out.add(candidate);
      }
    }
    return out;
  }

  /// Attempts an instant 0 ms exact lookup across user glossary (highest priority,
  /// honoring `matchMode` including `regex`, `keepOriginal`, `contains`, `exact`,
  /// `word`, and `caseSensitive`) and enabled built-in slang & emoji/emote packs.
  static String? matchExact({
    required String cleanedText,
    required Map<String, String> userGlossary,
    required String sourceLanguage,
    required String targetLanguage,
    List<GlossaryEntry> userGlossaryEntries = const [],
    bool builtInSlangEnabled = true,
    Iterable<String> enabledSlangPacks = SlangPackCategory.defaultEnabledIds,
  }) {
    final trimmed = cleanedText.trim();
    final normalized = GlossaryResolver.normalizeTerm(trimmed);
    if (normalized.isEmpty) return null;

    if (userGlossaryEntries.isNotEmpty) {
      final exactCase = GlossaryResolver.normalizeTerm(trimmed, caseSensitive: true);
      for (final entry in userGlossaryEntries) {
        if (entry.matchMode == GlossaryMatchMode.regex) {
          if (!GlossaryEntry.isValidRegexPattern(entry.sourceTerm)) continue;
          final re = RegExp('^(?:${entry.sourceTerm.trim()})\$', caseSensitive: entry.caseSensitive, unicode: true);
          final m = re.firstMatch(trimmed);
          if (m != null) {
            final expanded = _expandRegexTemplate(entry.targetTerm, m).trim();
            if (expanded.isNotEmpty) return expanded;
          }
          continue;
        }
        final entryNorm = GlossaryResolver.normalizeTerm(entry.sourceTerm, caseSensitive: entry.caseSensitive);
        final compare = entry.caseSensitive ? exactCase : normalized;
        if (entryNorm.isNotEmpty && entryNorm == compare) {
          if (entry.matchMode == GlossaryMatchMode.keepOriginal) return trimmed;
          if (entry.targetTerm.trim().isNotEmpty) return entry.targetTerm.trim();
        }
      }
    } else {
      for (final e in userGlossary.entries) {
        if (GlossaryResolver.normalizeTerm(e.key) == normalized && e.value.trim().isNotEmpty) {
          return e.value.trim();
        }
      }
    }
    if (!builtInSlangEnabled) return null;
    final builtIns = BuiltInSlangCatalog.resolveEnabled(
      enabledCategoryIds: enabledSlangPacks,
      sourceLanguage: sourceLanguage,
      targetLanguage: targetLanguage,
    );
    final candidates = _stretchedLookupCandidates(normalized);
    final exactCase = GlossaryResolver.normalizeTerm(trimmed, caseSensitive: true);
    for (final cand in candidates) {
      for (final b in builtIns) {
        if (b.caseSensitive) {
          if (GlossaryResolver.normalizeTerm(b.sourceTerm, caseSensitive: true) == exactCase) {
            return b.targetTerm;
          }
          continue;
        }
        final bNorm = GlossaryResolver.normalizeTerm(b.sourceTerm);
        if (bNorm == cand || bNorm.replaceAll('\uFE0F', '') == cand) {
          return b.targetTerm;
        }
      }
    }
    return null;
  }

  /// Replaces matched user-glossary rules (all [GlossaryMatchMode]s), built-in slang,
  /// emojis/kaomoji/7TV emotes, and special passthrough tokens (`@mentions`, `:emotes:`,
  /// custom camelCase emotes) with NMT-safe numeric placeholder tokens (`7731001`..) in a
  /// single non-overlapping span pass over the original [text] so placeholders can never nest.
  static ProtectedTranslationInput protect({
    required String text,
    required Map<String, String> userGlossary,
    required String sourceLanguage,
    required String targetLanguage,
    List<GlossaryEntry> userGlossaryEntries = const [],
    bool builtInSlangEnabled = true,
    Iterable<String> enabledSlangPacks = SlangPackCategory.defaultEnabledIds,
    bool protectSpecialFormats = true,
  }) {
    if (text.trim().isEmpty) {
      return ProtectedTranslationInput(maskedText: text, tokens: const {}, matchedTerms: const []);
    }

    final spans = <({int start, int end, String replacement, String source, String target, bool recordTerm})>[];
    final seen = <String>{};

    bool overlapsExisting(int start, int end) {
      for (final s in spans) {
        if (start < s.end && end > s.start) return true;
      }
      return false;
    }

    void addSpan({
      required int start,
      required int end,
      required String replacement,
      required String source,
      required String target,
      required bool recordTerm,
    }) {
      if (spans.length >= _maxProtectedTermsPerSentence) return;
      if (start < 0 || end <= start || replacement.isEmpty || overlapsExisting(start, end)) return;
      spans.add((
        start: start,
        end: end,
        replacement: replacement,
        source: source,
        target: target,
        recordTerm: recordTerm,
      ));
    }

    // 1. Rich user GlossaryEntry rules (`room > streamer > global`, full matchMode fidelity).
    if (userGlossaryEntries.isNotEmpty) {
      for (final entry in userGlossaryEntries) {
        if (spans.length >= _maxProtectedTermsPerSentence) break;
        if (entry.matchMode == GlossaryMatchMode.exact) {
          seen.add(GlossaryResolver.normalizeTerm(entry.sourceTerm));
          continue;
        }
        final src = entry.sourceTerm.trim();
        if (src.isEmpty) continue;
        if (entry.matchMode == GlossaryMatchMode.regex) {
          if (!GlossaryEntry.isValidRegexPattern(src)) continue;
          final re = RegExp(src, caseSensitive: entry.caseSensitive, unicode: true);
          for (final m in re.allMatches(text)) {
            if (spans.length >= _maxProtectedTermsPerSentence) break;
            final rawHit = m.group(0) ?? '';
            if (rawHit.isEmpty) continue;
            final replacement = _expandRegexTemplate(entry.targetTerm, m).trim();
            if (replacement.isEmpty) continue;
            addSpan(
              start: m.start,
              end: m.end,
              replacement: replacement,
              source: rawHit,
              target: replacement,
              recordTerm: true,
            );
          }
          continue;
        }

        final norm = GlossaryResolver.normalizeTerm(src);
        seen.add(norm);
        final wholeWord = entry.matchMode != GlossaryMatchMode.contains && _needsWordBoundary(src);
        final pattern = _buildTermPattern(src, wholeWord: wholeWord, caseSensitive: entry.caseSensitive);
        final isKeep = entry.matchMode == GlossaryMatchMode.keepOriginal;
        for (final m in pattern.allMatches(text)) {
          if (spans.length >= _maxProtectedTermsPerSentence) break;
          final hit = m.group(0) ?? '';
          final target = isKeep ? hit : entry.targetTerm.trim();
          if (target.isEmpty) continue;
          addSpan(
            start: m.start,
            end: m.end,
            replacement: target,
            source: isKeep ? hit : src,
            target: target,
            recordTerm: true,
          );
        }
      }
    } else {
      // 2. Legacy Map<String, String> user glossary entries (longest-first) when no rich entries provided.
      final userList = userGlossary.entries.where((e) => e.key.trim().isNotEmpty && e.value.trim().isNotEmpty).toList()
        ..sort((a, b) => b.key.length.compareTo(a.key.length));
      for (final e in userList) {
        if (spans.length >= _maxProtectedTermsPerSentence) break;
        final src = e.key.trim();
        final dst = e.value.trim();
        final norm = GlossaryResolver.normalizeTerm(src);
        if (!seen.add(norm)) continue;
        final pattern = _buildTermPattern(src, wholeWord: _needsWordBoundary(src));
        for (final m in pattern.allMatches(text)) {
          if (spans.length >= _maxProtectedTermsPerSentence) break;
          addSpan(start: m.start, end: m.end, replacement: dst, source: src, target: dst, recordTerm: true);
        }
      }
    }

    // 3. Special-format passthrough shield (`@mention`, `[表情]`, `:emote:`, custom camelCase channel emotes)
    // matched against original text BEFORE built-in slang so slang tokens inside `@Alice` never corrupt handles.
    if (protectSpecialFormats && spans.length < _maxProtectedTermsPerSentence) {
      for (final m in _specialPassthroughRe.allMatches(text)) {
        if (spans.length >= _maxProtectedTermsPerSentence) break;
        final rawToken = m.group(0) ?? '';
        if (rawToken.isEmpty) continue;
        addSpan(
          start: m.start,
          end: m.end,
          replacement: rawToken,
          source: rawToken,
          target: rawToken,
          recordTerm: false,
        );
      }
    }

    // 4. Enabled built-in slang, emoji, kaomoji & 7TV/BTTV emote packs (longest-first).
    if (builtInSlangEnabled && spans.length < _maxProtectedTermsPerSentence) {
      final isZhTarget = targetLanguage.trim().toLowerCase().startsWith('zh');
      if (isZhTarget && enabledSlangPacks.contains(SlangPackCategory.vtuberJa.id)) {
        for (final m in _inlineJaLaughRe.allMatches(text)) {
          if (spans.length >= _maxProtectedTermsPerSentence) break;
          final rawLaugh = m.group(0) ?? '';
          if (rawLaugh.isEmpty) continue;
          addSpan(start: m.start, end: m.end, replacement: '哈哈', source: rawLaugh, target: '哈哈', recordTerm: true);
        }
      }
      final builtIns = BuiltInSlangCatalog.resolveEnabled(
        enabledCategoryIds: enabledSlangPacks,
        sourceLanguage: sourceLanguage,
        targetLanguage: targetLanguage,
        includeExactOnly: false,
      );
      for (final b in builtIns) {
        if (spans.length >= _maxProtectedTermsPerSentence) break;
        final norm = GlossaryResolver.normalizeTerm(b.sourceTerm);
        if (!seen.add(norm)) continue;
        final pattern = _buildTermPattern(
          b.sourceTerm,
          wholeWord: b.wholeWord,
          caseSensitive: b.caseSensitive,
          katakanaWordBoundary: true,
        );
        for (final m in pattern.allMatches(text)) {
          if (spans.length >= _maxProtectedTermsPerSentence) break;
          addSpan(
            start: m.start,
            end: m.end,
            replacement: b.targetTerm,
            source: b.sourceTerm,
            target: b.targetTerm,
            recordTerm: true,
          );
        }
      }
    }

    if (spans.isEmpty) {
      return ProtectedTranslationInput(maskedText: text, tokens: const {}, matchedTerms: const []);
    }

    // Single left-to-right splice pass allocating one unique numeric token per non-overlapping span.
    spans.sort((a, b) => a.start.compareTo(b.start));
    final out = StringBuffer();
    final tokens = <String, String>{};
    final matched = <({String source, String target})>[];
    final recordedTerms = <String>{};
    var nextId = _tokenBase;
    var cursor = 0;

    for (final span in spans) {
      out.write(text.substring(cursor, span.start));
      var token = '${nextId++}';
      while (text.contains(token) || tokens.containsKey(token)) {
        token = '${nextId++}';
      }
      tokens[token] = span.replacement;
      out.write(token);
      if (span.recordTerm && recordedTerms.add('${span.source}=>${span.target}')) {
        matched.add((source: span.source, target: span.target));
      }
      cursor = span.end;
    }
    out.write(text.substring(cursor));

    return ProtectedTranslationInput(
      maskedText: out.toString(),
      tokens: Map.unmodifiable(tokens),
      matchedTerms: List.unmodifiable(matched),
    );
  }

  /// Restores placeholder tokens after NMT translation and applies targeted
  /// idiomatic Chinese post-cleanup.
  ///
  /// Literal slang repairs run BEFORE restoring protected tokens so user-defined
  /// glossary values are never rewritten by built-in substitutions.
  static RestoredTranslationOutput restore(
    String translated,
    ProtectedTranslationInput protected, {
    String targetLanguage = 'zh-CN',
    bool applySlangFixes = true,
  }) {
    final isZh = targetLanguage.trim().toLowerCase().startsWith('zh');
    var out = translated.trim();
    if (isZh && applySlangFixes) {
      out = polishChineseTranslation(out);
    }
    var restoredCount = 0;
    var exactMatchAll = true;
    for (final entry in protected.tokens.entries) {
      final token = entry.key;
      final firstIdx = out.indexOf(token);
      final lastIdx = out.lastIndexOf(token);
      // Require each allocated placeholder to appear EXACTLY once (neither dropped nor duplicated by NMT).
      if (firstIdx >= 0 && firstIdx == lastIdx) {
        out = out.replaceFirst(token, entry.value);
        restoredCount++;
      } else {
        exactMatchAll = false;
      }
    }
    if (isZh) {
      out = polishChineseTranslation(out, applySlangFixes: false);
    }
    return RestoredTranslationOutput(
      text: out,
      allTokensRestored: exactMatchAll && restoredCount == protected.tokens.length,
      restoredCount: restoredCount,
    );
  }

  /// Cleans awkward NMT spacing around restored Chinese terms and optionally
  /// repairs known literal gaming/streaming mistranslations when [applySlangFixes] is true.
  static String polishChineseTranslation(String text, {bool applySlangFixes = true}) {
    var out = text.trim();
    if (out.isEmpty) return out;
    if (applySlangFixes) {
      for (final (bad, good) in _zhPostNmtFixes) {
        if (out.contains(bad)) out = out.replaceAll(bad, good);
      }
    }
    // Collapse redundant spaces inserted between adjacent Chinese characters by NMT around placeholders.
    for (var i = 0; i < 3; i++) {
      final next = out.replaceAllMapped(_cjkAroundSpace, (m) => '${m[1]}${m[2]}');
      if (next == out) break;
      out = next;
    }
    return out.replaceAll(_trailingEllipsisOrDupSpace, ' ').trim();
  }

  /// Parses bulk plain text (`source=target`, `source -> target`, `source\ttarget`, CSV)
  /// into `(sourceTerm, targetTerm)` pairs for easy community dictionary import.
  static List<({String sourceTerm, String targetTerm})> parsePlainTextImport(String raw) {
    final out = <({String sourceTerm, String targetTerm})>[];
    for (final rawLine in raw.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#') || line.startsWith('//')) continue;
      String? left;
      String? right;
      for (final sep in const ['->', '=>', '\t', '=', '，', ',']) {
        final idx = line.indexOf(sep);
        if (idx > 0) {
          left = line.substring(0, idx).trim();
          right = line.substring(idx + sep.length).trim();
          break;
        }
      }
      if (left != null && right != null && left.isNotEmpty && right.isNotEmpty) {
        out.add((sourceTerm: left, targetTerm: right));
      }
    }
    return out;
  }

  /// Exports glossary entries as clean human-readable `source = target` lines.
  static String exportPlainText(Iterable<GlossaryEntry> entries) =>
      entries.map((e) => '${e.sourceTerm} = ${e.targetTerm}').join('\n');

  static bool _needsWordBoundary(String term) {
    if (term.isEmpty) return false;
    final first = term[0];
    final last = term[term.length - 1];
    return _asciiWordChar.hasMatch(first) && _asciiWordChar.hasMatch(last);
  }

  static RegExp _buildTermPattern(
    String term, {
    required bool wholeWord,
    bool caseSensitive = false,
    bool katakanaWordBoundary = false,
  }) {
    final escaped = RegExp.escape(term);
    if (!wholeWord) {
      // Prevent built-in Katakana loanword slang (e.g. `トロール`) from matching inside longer
      // Katakana compounds (`コントロール`, `パトロール`), while preserving explicit user `contains`.
      if (katakanaWordBoundary &&
          term.isNotEmpty &&
          _katakanaChar.hasMatch(term[0]) &&
          _katakanaChar.hasMatch(term[term.length - 1])) {
        return RegExp(
          '(?<![\\u30A1-\\u30FA\\u30FC])$escaped(?![\\u30A1-\\u30FA\\u30FC])',
          caseSensitive: caseSensitive,
          unicode: true,
        );
      }
      return RegExp(escaped, caseSensitive: caseSensitive, unicode: true);
    }
    return RegExp('(?<![A-Za-z0-9_])$escaped(?![A-Za-z0-9_])', caseSensitive: caseSensitive, unicode: true);
  }
}
