import 'package:live_translate/live_translate.dart';
import 'package:test/test.dart';

void main() {
  const clean = AsrTextPostProcessor.cleanChatForTranslation;

  test('removes known SOOP codes alone, in runs and alongside text', () {
    const codes = ['/고/', '/업/', '/꿀/', '/꿀잼/', '/업/', ''];
    for (final raw in ['/고/', '/업//업//업/', '/꿀잼//꿀잼//꿀잼/']) {
      expect(clean(raw, knownEmoteCodes: codes), isEmpty, reason: raw);
    }
    expect(clean('안녕 /꿀잼/', knownEmoteCodes: codes), '안녕');
  });

  test('preserves unknown slash and bracket prose and matches known codes literally', () {
    expect(clean('see /path/to [word] /고/'), 'see /path/to [word] /고/');
    expect(clean('a[x]+b [x] x', knownEmoteCodes: const ['[x]', '[x]+']), 'a b x');
  });

  test('removes whole emoji sequences without leaving modifiers or keycap digits', () {
    for (final emoji in ['😂', '👨‍👩‍👧‍👦', '🇺🇸', '👍🏽', '1️⃣', '🏴\u{E0067}\u{E0062}\u{E007F}']) {
      expect(clean(emoji), isEmpty, reason: emoji);
      expect(clean('a${emoji}b'), 'a b', reason: emoji);
    }
  });

  test('drops shortcodes, emote runs and punctuation-only messages', () {
    expect(clean('{:웃음:} :wave: [笑]【笑】 Kappa PogChamp!'), isEmpty);
    expect(clean('Poggers\u034F  😂😂  42'), 'Poggers 42');
  });
}
