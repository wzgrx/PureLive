part of 'settings.dart';

abstract final class _DanmakuSettings {
  // ---- danmaku (danmaku_settings_controller.dart:58-111) ----

  // Opt-in app-owned connection plans. Protocol-native recovery is independent.
  /// Optional connection policy: Managed.
  static const danmakuConnectionManaged = BoolSetting(
    'danmakuConnectionManaged',
    section: 'danmaku',
    defaultValue: false,
  );

  /// Optional connection policy: RetryEnabled.
  static const danmakuConnectionRetryEnabled = BoolSetting(
    'danmakuConnectionRetryEnabled',
    section: 'danmaku',
    defaultValue: false,
  );

  /// Optional connection policy: RetryCount.
  static const danmakuConnectionRetryCount = IntSetting(
    'danmakuConnectionRetryCount',
    section: 'danmaku',
    defaultValue: 3,
    min: 1,
    max: 20,
  );

  /// Optional connection policy: RetrySeconds.
  static const danmakuConnectionRetrySeconds = IntSetting(
    'danmakuConnectionRetrySeconds',
    section: 'danmaku',
    defaultValue: 15,
    min: 5,
    max: 300,
  );

  /// Optional connection policy: PeriodicEnabled.
  static const danmakuConnectionPeriodicEnabled = BoolSetting(
    'danmakuConnectionPeriodicEnabled',
    section: 'danmaku',
    defaultValue: false,
  );

  /// Optional connection policy: PeriodicSeconds.
  static const danmakuConnectionPeriodicSeconds = IntSetting(
    'danmakuConnectionPeriodicSeconds',
    section: 'danmaku',
    defaultValue: 600,
    min: 60,
    max: 86400,
  );

  /// Optional connection policy: CountdownEnabled.
  static const danmakuConnectionCountdownEnabled = BoolSetting(
    'danmakuConnectionCountdownEnabled',
    section: 'danmaku',
    defaultValue: false,
  );

  /// Optional connection policy: CountdownSeconds.
  static const danmakuConnectionCountdownSeconds = IntSetting(
    'danmakuConnectionCountdownSeconds',
    section: 'danmaku',
    defaultValue: 600,
    min: 10,
    max: 86400,
  );

  /// Optional connection policy: DailyEnabled.
  static const danmakuConnectionDailyEnabled = BoolSetting(
    'danmakuConnectionDailyEnabled',
    section: 'danmaku',
    defaultValue: false,
  );

  /// Optional connection policy: DailyMinute.
  static const danmakuConnectionDailyMinute = IntSetting(
    'danmakuConnectionDailyMinute',
    section: 'danmaku',
    defaultValue: 0,
    min: 0,
    max: 1439,
  );

  /// Remote scrolling remains the default screen style.
  static const danmakuScrollEnabled = BoolSetting('danmakuScrollEnabled', section: 'danmaku', defaultValue: true);

  /// Reverse remote scrolling without mirroring the text.
  static const danmakuReverse = BoolSetting('danmakuReverse', section: 'danmaku', defaultValue: false);

  /// Also show bounded remote messages at the top.
  static const danmakuTopEnabled = BoolSetting('danmakuTopEnabled', section: 'danmaku', defaultValue: false);

  /// Also show bounded remote messages at the bottom.
  static const danmakuBottomEnabled = BoolSetting('danmakuBottomEnabled', section: 'danmaku', defaultValue: false);

  /// The optional recent-message reading layer, separate from full chat history.
  static const danmakuListEnabled = BoolSetting('danmakuListEnabled', section: 'danmaku', defaultValue: false);

  /// Lifetime of optional fixed/list rows; legacy portrait rows keep eight seconds.
  static const danmakuFixedSeconds = IntSetting(
    'danmakuFixedSeconds',
    section: 'danmaku',
    defaultValue: 6,
    min: 3,
    max: 15,
  );

  /// Maximum rows in the optional recent-message layer.
  static const danmakuListRows = IntSetting('danmakuListRows', section: 'danmaku', defaultValue: 6, min: 1, max: 6);

  /// Hide danmaku.
  static const hideDanmaku = BoolSetting('hideDanmaku', section: 'danmaku', defaultValue: false);

  /// Hide emoji danmaku.
  static const noEmojiMode = BoolSetting('noEmojiMode', section: 'danmaku', defaultValue: false);

  /// Space kept free above the danmaku, in logical pixels (0..300 as 3.x's
  /// `_boundedDouble`, danmaku_settings_controller.dart:115; it was clamped
  /// to 0..1 here before, which turned a 3.x value of 40 into 1).
  static const danmakuTopArea = DoubleSetting('danmakuTopArea', section: 'danmaku', defaultValue: 0, min: 0, max: 300);

  /// Display area.
  static const danmakuArea = DoubleSetting('danmakuArea', section: 'danmaku', defaultValue: 1, min: 0, max: 1);

  /// Space kept free below the danmaku, in logical pixels (0..300, see
  /// [danmakuTopArea]; 3.x's default is 0.5).
  static const danmakuBottomArea = DoubleSetting(
    'danmakuBottomArea',
    section: 'danmaku',
    defaultValue: 0.5,
    min: 0,
    max: 300,
  );

  /// Scroll speed, pixels per second (20..400: 3.x clamped a stored or
  /// imported value, danmaku_settings_controller.dart:118, J01.2).
  static const danmakuSpeed = DoubleSetting('danmakuSpeed', section: 'danmaku', defaultValue: 120, min: 20, max: 400);

  /// Font size (10..60); the existing default stays 16.
  static const danmakuFontSize = DoubleSetting(
    'danmakuFontSize',
    section: 'danmaku',
    defaultValue: 16,
    min: 10,
    max: 60,
  );

  /// Font weight (100..900 in hundreds: 550 reads 600,
  /// danmaku_settings_controller.dart:41-44; J01.3).
  static const danmakuFontWeight = IntSetting(
    'danmakuFontWeight',
    section: 'danmaku',
    defaultValue: 500,
    min: 100,
    max: 900,
    step: 100,
  );

  /// Stroke width.
  static const danmakuFontBorder = DoubleSetting(
    'danmakuFontBorder',
    section: 'danmaku',
    defaultValue: 1.5,
    min: 0,
    max: 4,
  );

  /// Opacity.
  static const danmakuOpacity = DoubleSetting('danmakuOpacity', section: 'danmaku', defaultValue: 1, min: 0, max: 1);

  /// Show danmaku.
  static const enableDanmakuDisplay = BoolSetting('enableDanmakuDisplay', section: 'danmaku', defaultValue: true);

  /// Stroke.
  static const enableDanmakuStroke = BoolSetting('enableDanmakuStroke', section: 'danmaku', defaultValue: true);

  /// The chat list's look in the room (U.2a): `compact` lines ("用户名：" in
  /// a secondary colour, then the message) or 3.x's `card` per message.
  /// New in v4; 3.x always drew cards.
  static const danmakuListStyle = StringSetting(
    'danmakuListStyle',
    section: 'danmaku',
    defaultValue: 'compact',
    allowed: {'compact', 'card'},
  );

  /// Gifts appear as lines in the room's chat list (B-21; A08.6 c3, G1 A).
  /// New in v4 (3.x had no gift lines); the room kept it in `meta`
  /// (`live_play.showGifts`) before it was a setting, taken over once when
  /// the store opens.
  static const showChatGifts = BoolSetting('showChatGifts', section: 'danmaku', defaultValue: true);

  /// New (docs/A-界面设计/A08-弹幕界面/A08.15-聊天列表字号和行距; 3.x drew its cards at a fixed 14):
  /// the size of the room's chat list text ("列表文字大小"), 12..22; 0, the
  /// default, keeps the theme's body size as before (D-040). The marks of a
  /// line (chips, badges, the gift's picture, the avatar) follow it; the
  /// system text scale still applies on top. Out of range reads as 0.
  static const danmakuListFontSize = IntSetting(
    'danmakuListFontSize',
    section: 'danmaku',
    defaultValue: 0,
    min: 12,
    max: 22,
    resetOutOfRange: true,
  );

  /// New (A08.15): how far apart the chat list's lines sit ("行间距"):
  /// `compact` (half the gaps, the text 1.4 high), `standard` (the default,
  /// as before) or `loose` (1.5 times the gaps, the text 1.7 high).
  static const danmakuListLineSpacing = StringSetting(
    'danmakuListLineSpacing',
    section: 'danmaku',
    defaultValue: 'standard',
    allowed: {'compact', 'standard', 'loose'},
  );

  /// New (docs/A-界面设计/A08-弹幕界面/A08.12-礼物开关和飞行弹幕里的礼物; 3.x had no gift lines): the
  /// chat list keeps only the platform's gifts worth a mark ("只显示值钱的礼物":
  /// `LiveGiftTier.valuable` and up, about 10 yuan); free and cheap ones
  /// are left out, a combo shows once its total gets there. Off by default
  /// (D-040: nothing changes for old users); it acts only while
  /// [showChatGifts] is on. Local gifts always show.
  static const chatGiftsAboveTier = BoolSetting('chatGiftsAboveTier', section: 'danmaku', defaultValue: false);

  /// New (A08.12): a gift line writes the value of the platforms whose rate
  /// is fixed in yuan ("礼物价值换算成元": 1000 gold seeds, 10 Missevan
  /// diamonds, 10 Douyin coins are 1 yuan); other units stay the platform's.
  /// Off by default (D-040).
  static const giftValueInYuan = BoolSetting('giftValueInYuan', section: 'danmaku', defaultValue: false);

  /// New (A08.12): the platform's gifts worth a mark fly over the picture
  /// as danmaku of their own look ("飞行弹幕显示礼物"; the room, fullscreen,
  /// the mini windows, the multi-view and the TV): a precious one stands at
  /// the top for 4 s, a combo flies when it starts and once more with its
  /// total, at most 3 a second. Off by default (D-040); independent of
  /// [showChatGifts].
  static const danmakuShowGifts = BoolSetting('danmakuShowGifts', section: 'danmaku', defaultValue: false);

  /// Shows an entry over fullscreen video while a super chat is active.
  static const showFullscreenSuperChat = BoolSetting('showFullscreenSuperChat', section: 'danmaku', defaultValue: true);

  /// New (docs/D-弹幕/D07-礼物和付费消息/D07.2-醒目留言平台表和价格单位; 3.x had no
  /// memberships): a membership or subscription the platform reports
  /// (Bilibili's guards, YouTube's memberships, Twitch's, CHZZK's, Kick's
  /// and Picarto's subscriptions) is also a card among the super chats
  /// ("上舰和开会员进醒目留言"), for as long as a super chat of its price; the
  /// chat list keeps its one line either way. On by default: the exception
  /// D-040 names (V03.5 §6.6: only the super chats get more cards).
  static const superChatIncludesMembership = BoolSetting(
    'superChatIncludesMembership',
    section: 'danmaku',
    defaultValue: true,
  );

  /// New (docs/A-界面设计/A08-弹幕界面/A08.10-弹幕列表名字和内容分开; 3.x has no such setting): the
  /// room's chat list names who sent each line ("显示用户名"); off, it shows
  /// only what was said. On by default, as 3.x and before. The flying
  /// danmaku never show names; the long-press card always does.
  static const showChatNames = BoolSetting('showChatNames', section: 'danmaku', defaultValue: true);

  /// New (docs/A-界面设计/A07-直播间界面/A07.10-暂停状态/brief.md c3; 3.x has no such setting): what the
  /// platform's flying danmaku do while the video is paused ("暂停时的弹幕"):
  /// `pause` stands them with the video (the default, as 3.x's main
  /// picture), `continue` lets them fly on and new ones in. Danmaku composed
  /// on this device fly on either way.
  static const danmakuPausedBehavior = StringSetting(
    'danmakuPausedBehavior',
    section: 'danmaku',
    defaultValue: 'pause',
    allowed: {'pause', 'continue'},
  );

  /// Frame rate.
  static const danmakuFps = IntSetting('danmakuFps', section: 'danmaku', defaultValue: 60, min: 30, max: 240);

  /// Automatic frame rate.
  static const danmakuAutoFps = BoolSetting('danmakuAutoFps', section: 'danmaku', defaultValue: true);

  /// New (docs/D-弹幕/D05-弹幕设置生效/D05.2-同屏最大弹幕条数可以设置; V01.4, D-036): at most this many
  /// of the platform's danmaku fly over the picture at once ("同屏最大弹幕条数";
  /// 3.x always 48, the default). Danmaku composed on this device do not
  /// count. 10..120; a value out of range (pure_live_TV's backups store 0
  /// for "by device") reads as 48.
  static const danmakuMaxVisibleCount = IntSetting(
    'danmakuMaxVisibleCount',
    section: 'danmaku',
    defaultValue: 48,
    min: 10,
    max: 120,
    resetOutOfRange: true,
  );

  /// Tap a danmaku for actions.
  static const enableDanmakuTapInteraction = BoolSetting(
    'enableDanmakuTapInteraction',
    section: 'danmaku',
    defaultValue: true,
  );

  /// Long-press a danmaku for actions.
  static const enableDanmakuLongPressInteraction = BoolSetting(
    'enableDanmakuLongPressInteraction',
    section: 'danmaku',
    defaultValue: true,
  );

  /// New (docs/D-弹幕/D03-飞行弹幕引擎/D03.4-按住飞行弹幕让它停住; V01.3, D-036): a finger pressing a
  /// flying danmaku on the room's picture pins that one where it is, the
  /// others fly on; it flies on when the finger lifts or moves away
  /// ("按住飞行弹幕让它停住"). On by default (D-039, the one exception to
  /// D-036's "nothing changes for old users"); off, the picture behaves as
  /// 3.x's. The tap and long-press actions are unchanged either way.
  static const holdDanmakuOnPress = BoolSetting('holdDanmakuOnPress', section: 'danmaku', defaultValue: true);

  /// Collapse repeats.
  static const collapseRepeatedDanmaku = BoolSetting(
    'collapseRepeatedDanmaku',
    section: 'danmaku',
    defaultValue: false,
  );

  /// Repeat window, seconds (1..30, danmaku_settings_controller.dart:260).
  static const repeatedDanmakuWindowSeconds = IntSetting(
    'repeatedDanmakuWindowSeconds',
    section: 'danmaku',
    defaultValue: 5,
    min: 1,
    max: 30,
  );

  /// Saved danmaku template.
  static const savedDanmakuTemplate = StringSetting('savedDanmakuTemplate', section: 'danmaku', defaultValue: '');

  /// Danmaku font id.
  static const danmakuFontFamilyName = StringSetting(
    'danmakuFontFamilyName',
    section: 'danmaku',
    defaultValue: 'Default',
  );

  /// Danmaku in PiP.
  static const enablePipDanmaku = BoolSetting('enablePipDanmaku', section: 'danmaku', defaultValue: true);

  /// Translated danmaku in PiP / mini windows when live translation is enabled.
  static const enablePipDanmakuTranslate = BoolSetting(
    'enablePipDanmakuTranslate',
    section: 'danmaku',
    defaultValue: true,
  );

  /// Compact speech captions in PiP / mini windows when live translation is enabled.
  static const enablePipCaptions = BoolSetting('enablePipCaptions', section: 'danmaku', defaultValue: true);

  /// PiP danmaku scaling.
  static const pipDanmakuAutoScale = BoolSetting('pipDanmakuAutoScale', section: 'danmaku', defaultValue: true);

  /// PiP: hide emoji (3.x's Hive key is misspelt; backups use the right name).
  static const pipDanmakuNoEmojiMode = BoolSetting(
    'pipDanmaNoEmojiMode',
    section: 'danmaku',
    defaultValue: false,
    backupKey: 'pipDanmakuNoEmojiMode',
  );

  /// PiP: original colours.
  static const pipDanmakuUseOriginalColor = BoolSetting(
    'pipDanmakuUseOriginalColor',
    section: 'danmaku',
    defaultValue: true,
  );

  /// PiP colour, ARGB.
  static const pipDanmakuColor = IntSetting('pipDanmakuColor', section: 'danmaku', defaultValue: 0xFFFFFFFF);

  // The PiP ranges are 3.x's on a backup import, which its PiP page's
  // sliders also kept to (danmaku_settings_controller.dart:272-291, J01.2).

  /// PiP font size (8..24).
  static const pipDanmakuFontSize = DoubleSetting(
    'pipDanmakuFontSize',
    section: 'danmaku',
    defaultValue: 12,
    min: 8,
    max: 24,
  );

  /// PiP font weight (100..900 in hundreds, as [danmakuFontWeight]).
  static const pipDanmakuFontWeight = IntSetting(
    'pipDanmakuFontWeight',
    section: 'danmaku',
    defaultValue: 500,
    min: 100,
    max: 900,
    step: 100,
  );

  /// PiP speed (20..400).
  static const pipDanmakuSpeed = DoubleSetting(
    'pipDanmakuSpeed',
    section: 'danmaku',
    defaultValue: 90,
    min: 20,
    max: 400,
  );

  /// PiP opacity (0.1..1).
  static const pipDanmakuOpacity = DoubleSetting(
    'pipDanmakuOpacity',
    section: 'danmaku',
    defaultValue: 0.9,
    min: 0.1,
    max: 1,
  );

  /// PiP area (0.1..1).
  static const pipDanmakuArea = DoubleSetting(
    'pipDanmakuArea',
    section: 'danmaku',
    defaultValue: 0.5,
    min: 0.1,
    max: 1,
  );

  /// PiP visible count (1..20).
  static const pipDanmakuMaxVisibleCount = IntSetting(
    'pipDanmakuMaxVisibleCount',
    section: 'danmaku',
    defaultValue: 6,
    min: 1,
    max: 20,
  );

  /// PiP emit interval, seconds (0.05..2).
  static const pipDanmakuEmitInterval = DoubleSetting(
    'pipDanmakuEmitInterval',
    section: 'danmaku',
    defaultValue: 0.35,
    min: 0.05,
    max: 2,
  );

  /// PiP frame rate (15..240).
  static const pipDanmakuFps = IntSetting('pipDanmakuFps', section: 'danmaku', defaultValue: 30, min: 15, max: 240);

  /// PiP automatic frame rate.
  static const pipDanmakuAutoFps = BoolSetting('pipDanmakuAutoFps', section: 'danmaku', defaultValue: true);

  /// Drop Douyu's suspected bot messages.
  static const filterDouyuSuspectedAutomatedMessages = BoolSetting(
    'filterDouyuSuspectedAutomatedMessages',
    section: 'danmaku',
    defaultValue: false,
  );

  /// Show only chromatic platform chat; off for existing installations.
  static const danmakuColoredOnly = BoolSetting('danmakuColoredOnly', section: 'danmaku', defaultValue: false);

  /// Minimum known sender level; zero leaves levels unrestricted.
  static const danmakuMinUserLevel = IntSetting(
    'danmakuMinUserLevel',
    section: 'danmaku',
    defaultValue: 0,
    min: 0,
    max: 999,
  );

  /// Minimum known fan badge level; zero leaves badge levels unrestricted.
  static const danmakuMinFansLevel = IntSetting(
    'danmakuMinFansLevel',
    section: 'danmaku',
    defaultValue: 0,
    min: 0,
    max: 999,
  );

  /// Persistent list reminder; closing its banner does not disable it.
  static const showCellularWarning = BoolSetting('showCellularWarning', section: 'player', defaultValue: true);

  /// Similarity filter.
  static const enableDanmakuSimilarityFilter = BoolSetting(
    'enableDanmakuSimilarityFilter',
    section: 'danmaku',
    defaultValue: false,
  );

  /// Similarity threshold, percent (50..100).
  static const danmakuSimilarityThreshold = IntSetting(
    'danmakuSimilarityThreshold',
    section: 'danmaku',
    defaultValue: 85,
    min: 50,
    max: 100,
  );

  /// Similarity cache duration (1..60, danmaku_settings_controller.dart:126).
  static const danmakuSimilarityCacheDuration = IntSetting(
    'danmakuSimilarityCacheDuration',
    section: 'danmaku',
    defaultValue: 3,
    min: 1,
    max: 60,
  );

  /// Similarity cache size (20..1000, danmaku_settings_controller.dart:127).
  static const danmakuSimilarityMaxCacheSize = IntSetting(
    'danmakuSimilarityMaxCacheSize',
    section: 'danmaku',
    defaultValue: 100,
    min: 20,
    max: 1000,
  );

  /// New (docs/D-弹幕/D02-过滤和屏蔽/D02.2-正则屏蔽和更多屏蔽; V03.6 E11, D-040): a platform
  /// message that is nothing but emoticons (pictures or Unicode emoji) is
  /// hidden ("屏蔽只有表情的弹幕"). Off by default, as 3.x, which had no such
  /// block.
  static const blockEmoteOnlyDanmaku = BoolSetting('blockEmoteOnlyDanmaku', section: 'danmaku', defaultValue: false);

  /// New (D02.2, as [blockEmoteOnlyDanmaku]): a platform message longer than
  /// [blockLongDanmakuLength] characters is hidden ("屏蔽超长弹幕"). Off by
  /// default, as 3.x.
  static const blockLongDanmaku = BoolSetting('blockLongDanmaku', section: 'danmaku', defaultValue: false);

  /// New (D02.2): the most characters [blockLongDanmaku] lets through, an
  /// emoticon counting as one (10..100).
  static const blockLongDanmakuLength = IntSetting(
    'blockLongDanmakuLength',
    section: 'danmaku',
    defaultValue: 30,
    min: 10,
    max: 100,
  );

  /// New (UPGRADES B-13): YouTube "Live chat" (every message) instead of
  /// the web page's default "Top chat".
  static const youtubeShowAllChat = BoolSetting('youtubeShowAllChat', section: 'danmaku', defaultValue: false);

  static const List<Setting<Object>> danmaku = [
    danmakuConnectionManaged,
    danmakuConnectionRetryEnabled,
    danmakuConnectionRetryCount,
    danmakuConnectionRetrySeconds,
    danmakuConnectionPeriodicEnabled,
    danmakuConnectionPeriodicSeconds,
    danmakuConnectionCountdownEnabled,
    danmakuConnectionCountdownSeconds,
    danmakuConnectionDailyEnabled,
    danmakuConnectionDailyMinute,
    danmakuScrollEnabled,
    danmakuReverse,
    danmakuTopEnabled,
    danmakuBottomEnabled,
    danmakuListEnabled,
    danmakuFixedSeconds,
    danmakuListRows,
    hideDanmaku,
    noEmojiMode,
    danmakuTopArea,
    danmakuArea,
    danmakuBottomArea,
    danmakuSpeed,
    danmakuFontSize,
    danmakuFontWeight,
    danmakuFontBorder,
    danmakuOpacity,
    enableDanmakuDisplay,
    enableDanmakuStroke,
    danmakuListStyle,
    danmakuListFontSize,
    danmakuListLineSpacing,
    showChatGifts,
    chatGiftsAboveTier,
    giftValueInYuan,
    danmakuShowGifts,
    superChatIncludesMembership,
    showFullscreenSuperChat,
    showChatNames,
    danmakuPausedBehavior,
    danmakuFps,
    danmakuAutoFps,
    danmakuMaxVisibleCount,
    enableDanmakuTapInteraction,
    enableDanmakuLongPressInteraction,
    holdDanmakuOnPress,
    collapseRepeatedDanmaku,
    repeatedDanmakuWindowSeconds,
    savedDanmakuTemplate,
    danmakuFontFamilyName,
    enablePipDanmaku,
    enablePipDanmakuTranslate,
    enablePipCaptions,
    pipDanmakuAutoScale,
    pipDanmakuNoEmojiMode,
    pipDanmakuUseOriginalColor,
    pipDanmakuColor,
    pipDanmakuFontSize,
    pipDanmakuFontWeight,
    pipDanmakuSpeed,
    pipDanmakuOpacity,
    pipDanmakuArea,
    pipDanmakuMaxVisibleCount,
    pipDanmakuEmitInterval,
    pipDanmakuFps,
    pipDanmakuAutoFps,
    filterDouyuSuspectedAutomatedMessages,
    danmakuColoredOnly,
    danmakuMinUserLevel,
    danmakuMinFansLevel,
    showCellularWarning,
    enableDanmakuSimilarityFilter,
    danmakuSimilarityThreshold,
    danmakuSimilarityCacheDuration,
    danmakuSimilarityMaxCacheSize,
    blockEmoteOnlyDanmaku,
    blockLongDanmaku,
    blockLongDanmakuLength,
    youtubeShowAllChat,
  ];
}
