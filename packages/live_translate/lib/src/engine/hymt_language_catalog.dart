/// Official Hy-MT3 language code and localized prompt names.
typedef HyMtLanguageEntry = ({String code, String enName, String zhName});

/// Resolves BCP-47 tags to the 102 languages in the Hy-MT3 catalog.
abstract final class HyMtLanguageCatalog {
  /// Number of supported languages, excluding aliases.
  static int get supportedCount => _languages.length;

  /// Looks up the most specific supported tag, falling back to its base language.
  static HyMtLanguageEntry? languageEntry(String tag) {
    var key = tag.trim().toLowerCase().replaceAll('_', '-');
    while (key.isNotEmpty) {
      final code = switch (key) {
        'zh-cn' || 'zh-hans' => 'zh',
        'zh-tw' || 'zh-hant' || 'zh-hk' || 'zh-mo' || 'zh-tr' => 'zh-TR',
        'zh-yue' => 'yue',
        'fil' => 'tl',
        'no' => 'nb',
        'iw' => 'he',
        'in' => 'id',
        'kk-cyrl' => 'kk-Cyrl',
        'mn-cyrl' => 'mn-Cyrl',
        _ => key,
      };
      final names = _languages[code];
      if (names != null) return (code: code, enName: names.enName, zhName: names.zhName);
      final end = key.lastIndexOf('-');
      if (end < 0) break;
      key = key.substring(0, end);
    }
    return null;
  }

  /// Uses Chinese names for Chinese targets and English names otherwise.
  static String targetLanguageName(String tag) {
    final entry = languageEntry(tag);
    if (entry == null) return tag.trim().isEmpty ? '中文' : tag.trim();
    return switch (entry.code) {
      'zh' || 'zh-TR' || 'yue' => entry.zhName,
      _ => entry.enName,
    };
  }

  static const _languages = <String, ({String enName, String zhName})>{
    'af': (enName: 'Afrikaans', zhName: '南非荷兰语'),
    'am': (enName: 'Amharic', zhName: '阿姆哈拉语'),
    'ar': (enName: 'Arabic', zhName: '阿拉伯语'),
    'as': (enName: 'Assamese', zhName: '阿萨姆语'),
    'az': (enName: 'Azerbaijani', zhName: '阿塞拜疆语'),
    'ba': (enName: 'Bashkir', zhName: '巴什基尔语'),
    'be': (enName: 'Belarusian', zhName: '白俄罗斯语'),
    'bg': (enName: 'Bulgarian', zhName: '保加利亚语'),
    'bn': (enName: 'Bengali', zhName: '孟加拉语'),
    'bo': (enName: 'Tibetan', zhName: '藏语'),
    'ca': (enName: 'Catalan', zhName: '加泰罗尼亚语'),
    'ceb': (enName: 'Cebuano', zhName: '宿务语'),
    'ckb': (enName: 'Central Kurdish', zhName: '中库尔德语'),
    'cs': (enName: 'Czech', zhName: '捷克语'),
    'cy': (enName: 'Welsh', zhName: '威尔士语'),
    'da': (enName: 'Danish', zhName: '丹麦语'),
    'de': (enName: 'German', zhName: '德语'),
    'el': (enName: 'Greek', zhName: '希腊语'),
    'en': (enName: 'English', zhName: '英语'),
    'eo': (enName: 'Esperanto', zhName: '世界语'),
    'es': (enName: 'Spanish', zhName: '西班牙语'),
    'et': (enName: 'Estonian', zhName: '爱沙尼亚语'),
    'eu': (enName: 'Basque', zhName: '巴斯克语'),
    'fa': (enName: 'Persian', zhName: '波斯语'),
    'fi': (enName: 'Finnish', zhName: '芬兰语'),
    'fr': (enName: 'French', zhName: '法语'),
    'ga': (enName: 'Irish', zhName: '爱尔兰语'),
    'gd': (enName: 'Scottish Gaelic', zhName: '苏格兰盖尔语'),
    'gl': (enName: 'Galician', zhName: '加利西亚语'),
    'gu': (enName: 'Gujarati', zhName: '古吉拉特语'),
    'he': (enName: 'Hebrew', zhName: '希伯来语'),
    'hi': (enName: 'Hindi', zhName: '印地语'),
    'hr': (enName: 'Croatian', zhName: '克罗地亚语'),
    'ht': (enName: 'Haitian Creole', zhName: '海地克里奥尔语'),
    'hu': (enName: 'Hungarian', zhName: '匈牙利语'),
    'hy': (enName: 'Armenian', zhName: '亚美尼亚语'),
    'id': (enName: 'Indonesian', zhName: '印尼语'),
    'is': (enName: 'Icelandic', zhName: '冰岛语'),
    'it': (enName: 'Italian', zhName: '意大利语'),
    'ja': (enName: 'Japanese', zhName: '日语'),
    'jv': (enName: 'Javanese', zhName: '爪哇语'),
    'ka': (enName: 'Georgian', zhName: '格鲁吉亚语'),
    'kk': (enName: 'Arabic Kazakh', zhName: '阿拉伯字母哈萨克语'),
    'kk-Cyrl': (enName: 'Cyrillic Kazakh', zhName: '西里尔哈萨克语'),
    'km': (enName: 'Khmer', zhName: '高棉语'),
    'kn': (enName: 'Kannada', zhName: '卡纳达语'),
    'ko': (enName: 'Korean', zhName: '韩语'),
    'ku': (enName: 'Kurdish', zhName: '库尔德语'),
    'ky': (enName: 'Kyrgyz', zhName: '吉尔吉斯语'),
    'lb': (enName: 'Luxembourgish', zhName: '卢森堡语'),
    'lo': (enName: 'Lao', zhName: '老挝语'),
    'lt': (enName: 'Lithuanian', zhName: '立陶宛语'),
    'lv': (enName: 'Latvian', zhName: '拉脱维亚语'),
    'mg': (enName: 'Malagasy', zhName: '马达加斯加语'),
    'mk': (enName: 'Macedonian', zhName: '马其顿语'),
    'ml': (enName: 'Malayalam', zhName: '马拉雅拉姆语'),
    'mn': (enName: 'Traditional Mongolian', zhName: '传统蒙古语'),
    'mn-Cyrl': (enName: 'Cyrillic Mongolian', zhName: '西里尔蒙古语'),
    'mr': (enName: 'Marathi', zhName: '马拉地语'),
    'ms': (enName: 'Malay', zhName: '马来语'),
    'mt': (enName: 'Maltese', zhName: '马耳他语'),
    'my': (enName: 'Burmese', zhName: '缅甸语'),
    'nb': (enName: 'Norwegian', zhName: '挪威语'),
    'ne': (enName: 'Nepali', zhName: '尼泊尔语'),
    'nl': (enName: 'Dutch', zhName: '荷兰语'),
    'nn': (enName: 'Norwegian Nynorsk', zhName: '新挪威语'),
    'or': (enName: 'Odia', zhName: '奥里亚语'),
    'pa': (enName: 'Punjabi', zhName: '旁遮普语'),
    'pl': (enName: 'Polish', zhName: '波兰语'),
    'ps': (enName: 'Pashto', zhName: '普什图语'),
    'pt': (enName: 'Portuguese', zhName: '葡萄牙语'),
    'ro': (enName: 'Romanian', zhName: '罗马尼亚语'),
    'ru': (enName: 'Russian', zhName: '俄语'),
    'sa': (enName: 'Sanskrit', zhName: '梵语'),
    'sd': (enName: 'Sindhi', zhName: '信德语'),
    'si': (enName: 'Sinhala', zhName: '僧伽罗语'),
    'sk': (enName: 'Slovak', zhName: '斯洛伐克语'),
    'sl': (enName: 'Slovenian', zhName: '斯洛文尼亚语'),
    'so': (enName: 'Somali', zhName: '索马里语'),
    'sq': (enName: 'Albanian', zhName: '阿尔巴尼亚语'),
    'sr': (enName: 'Serbian', zhName: '塞尔维亚语'),
    'su': (enName: 'Sundanese', zhName: '巽他语'),
    'sv': (enName: 'Swedish', zhName: '瑞典语'),
    'sw': (enName: 'Swahili', zhName: '斯瓦希里语'),
    'ta': (enName: 'Tamil', zhName: '泰米尔语'),
    'te': (enName: 'Telugu', zhName: '泰卢固语'),
    'tg': (enName: 'Tajik', zhName: '塔吉克语'),
    'th': (enName: 'Thai', zhName: '泰语'),
    'tk': (enName: 'Turkmen', zhName: '土库曼语'),
    'tl': (enName: 'Filipino', zhName: '菲律宾语'),
    'tr': (enName: 'Turkish', zhName: '土耳其语'),
    'tt': (enName: 'Tatar', zhName: '鞑靼语'),
    'ug': (enName: 'Uyghur', zhName: '维吾尔语'),
    'uk': (enName: 'Ukrainian', zhName: '乌克兰语'),
    'ur': (enName: 'Urdu', zhName: '乌尔都语'),
    'uz': (enName: 'Uzbek', zhName: '乌兹别克语'),
    'vi': (enName: 'Vietnamese', zhName: '越南语'),
    'war': (enName: 'Waray', zhName: '瓦瑞语'),
    'yi': (enName: 'Yiddish', zhName: '意第绪语'),
    'yue': (enName: 'Cantonese', zhName: '粤语'),
    'zh': (enName: 'Chinese', zhName: '中文'),
    'zh-TR': (enName: 'Traditional Chinese', zhName: '繁体中文'),
  };
}
