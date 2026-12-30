import 'package:live_translate/live_translate.dart';
import 'package:test/test.dart';

import 'test_fakes.dart';

void main() {
  test('explicit language outranks platform and title, including Cantonese aliases', () {
    for (final entry in const {
      ' ZH-HK ': 'yue',
      'zh_HK': 'yue',
      'zh-yue': 'yue',
      'yue': 'yue',
      'zh-CN': 'zh',
      'EN_us': 'en',
      'ko': 'ko',
      'fr': 'fr',
    }.entries) {
      expect(
        resolveEffectiveAsrLanguage(configuredSourceLanguage: entry.key, platformId: 'huya', roomTitle: 'かな'),
        entry.value,
      );
    }
  });

  test('script takes priority, Han disambiguates mixed platforms and global titles can stay auto', () {
    String resolve(String platform, [String title = '']) =>
        resolveEffectiveAsrLanguage(configuredSourceLanguage: ' AUTO ', platformId: platform, roomTitle: title);
    for (final platform in [' HUYA ', 'douyu', 'bilibili', 'douyin', 'cc', 'acfun', 'baidulive', 'missevan']) {
      expect(resolve(platform), 'zh');
      expect(resolve(platform, '配信中です'), 'ja');
      expect(resolve(platform, '한국어'), 'ko');
    }
    expect(resolve('twitch', 'ゲーム 한국'), 'ja');
    expect(resolve('huya', 'CS2 Major English Broadcast'), 'auto');
    expect(resolve('douyu', 'ABCD 123 EFG'), 'zh');
    expect(resolve('douyu', 'ABCD 123 EFGH'), 'auto');
    expect(resolve('bilibili', 'CS2 Major English 中文'), 'zh');
    expect(resolve('youtube', 'player id in de dust'), 'auto');
    expect(resolve('kick', '中文'), 'zh');
    expect(resolve('twitch'), 'en');
    expect(resolve('showroom', '東京'), 'ja');
    expect(resolve('chzzk'), 'ko');
    expect(resolve('pandalive'), 'ko');
    expect(resolve('youtube', '中文'), 'zh');
    expect(resolve('iptv', 'Live'), 'auto');
    expect(resolve('', 'カナ'), 'ja');
    expect(resolveEffectiveAsrLanguage(configuredSourceLanguage: ''), 'auto');
  });

  test('scripts and explicit language cues override platform defaults', () {
    for (final entry in const {
      'สวัสดี': 'th',
      'Привет': 'ru',
      'مرحبا': 'ar',
      'नमस्ते': 'hi',
      '[粤语] 直播': 'yue',
      '【HK】': 'yue',
      '[FR] live': 'fr',
      '[ES]': 'es',
      '(DE)': 'de',
      '[VI]': 'vi',
      'Tiếng Việt': 'vi',
      '（ID）': 'id',
      'Português': 'pt',
      'English only': 'en',
      '[JP]': 'ja',
      '[KR]': 'ko',
    }.entries) {
      expect(
        resolveEffectiveAsrLanguage(configuredSourceLanguage: 'auto', platformId: 'huya', roomTitle: entry.key),
        entry.value,
        reason: entry.key,
      );
    }
  });

  test('Parakeet covers 25 languages and Dolphin and punctuation have distinct catalog roles', () {
    expect(
      OfflineModelCatalog.parakeetTdt06bV3Int8.supportedSourceLanguages,
      'auto bg hr cs da nl en et fi fr de el hu it lv lt mt pl pt ro ru sk sl es sv uk'.split(' '),
    );
    const dolphin = OfflineModelCatalog.dolphinSmallCtcInt8;
    const punctuation = OfflineModelCatalog.punctCtTransformerZhEnInt8;
    expect(OfflineModelCatalog.curatedMobileAsrModels, contains(dolphin));
    expect(OfflineModelCatalog.curatedDesktopAsrModels, contains(dolphin));
    expect(OfflineModelCatalog.runnableAsrModels.where((m) => m == dolphin), hasLength(1));
    expect(dolphin.supportedSourceLanguages, containsAll(['th', 'vi', 'ar', 'hi']));
    expect(OfflineModelPackManager.bundleChecksums(dolphin.modelId), hasLength(2));
    expect(punctuation.kind, OfflineModelKind.punctuation);
    expect(punctuation.supportedSourceLanguages, ['zh', 'yue']);
    expect(OfflineModelPackManager.bundleChecksums(punctuation.modelId), hasLength(1));
    expect(OfflineModelCatalog.runnablePunctuationModels, [punctuation]);
    expect(OfflineModelCatalog.allRunnableModels, contains(punctuation));
    expect(OfflineModelCatalog.runnableAsrModels, isNot(contains(punctuation)));
  });

  test('ASR restarts only for changed hints and opens once on a deferred room transition', () async {
    final ctrl = TranslationSessionController(initialPreferences: const TranslationPreferences(enabled: true));
    addTearDown(ctrl.dispose);
    final audio = FakeAudioSource();
    final speech = FakeSpeechProvider();
    final text = FakeTextTranslator();
    Future<void> configure(String? hint, {bool defer = false}) => ctrl.configureEndpoints(
      textTranslator: text,
      audioSource: audio,
      speechProvider: speech,
      effectiveAsrLanguage: hint,
      deferReconcile: defer,
    );
    await configure(null);
    await ctrl.enterRoom(roomKey: 'youtube:1');
    await configure('');
    await configure('auto');
    expect(speech.openCount, 1);
    expect(speech.lastRequest!.resolvedAsrLanguage, 'auto');
    await configure('ja');
    await configure('ja');
    expect(speech.openCount, 2);
    expect(speech.lastRequest!.resolvedAsrLanguage, 'ja');
    await configure('ko', defer: true);
    expect(speech.openCount, 2);
    await ctrl.enterRoom(roomKey: 'chzzk:2');
    expect(speech.openCount, 3);
    expect(speech.lastRequest!.resolvedAsrLanguage, 'ko');
    expect(speech.lastRequest!.sourceLanguage, 'auto');
    expect(ctrl.preferences.sourceLanguage, 'auto');
    expect(ctrl.activeSpeechAudioConsumerCount, 1);
  });
}
