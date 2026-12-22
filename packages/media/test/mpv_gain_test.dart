import 'package:astra_media/astra_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

class _Backend extends Fake implements NativePlayer {
  _Backend(this.options);
  final Map<String, String> options;
  double level = 100;
  bool loseReadback = false;

  @override
  Future<String> getProperty(
    String property, {
    bool waitForInitialization = true,
  }) async => loseReadback ? '' : options[property] ?? '';

  @override
  Future<void> setProperty(
    String property,
    String value, {
    bool waitForInitialization = true,
  }) async {
    if (options.containsKey(property)) options[property] = value;
  }

  @override
  Future<void> setVolume(double volume, {bool synchronized = true}) async =>
      level = volume;
}

class _Decoder extends MpvDecoder {
  _Decoder(_Backend backend) : player = Player(platformPlayer: backend);
  @override
  final Player player;
}

void main() {
  test('a legacy mpv can trim muted rooms and must confirm a reset after lost readback', () async {
    final old = _Backend({
      'replaygain': 'no',
      'replaygain-fallback': '0.000000',
    });
    final decoder = _Decoder(old);
    expect(await decoder.output(0, -6), isTrue);
    expect((old.level, old.options['replaygain-fallback']), (0, '-6'));
    expect(await decoder.output(0, 0), isTrue);
    old.loseReadback = true;
    expect(await decoder.output(50, 6), isFalse);
    old.loseReadback = false;
    expect(await decoder.output(50, 0), isTrue);
    expect((old.level, old.options['replaygain-fallback']), (50, '0'));
  });

  test(
    'never stack gain controls or overwrite an existing ReplayGain policy',
    () async {
      final modern = _Backend({
        'volume-gain': '0',
        'replaygain': 'no',
        'replaygain-fallback': '0',
      });
      expect(await _Decoder(modern).output(75, 6), isTrue);
      expect(
        (modern.options['volume-gain'], modern.options['replaygain-fallback']),
        ('6', '0'),
      );
      for (final (mode, gain) in [('track', '0'), ('no', '2')]) {
        final configured = _Backend({
          'replaygain': mode,
          'replaygain-fallback': gain,
        });
        expect(await _Decoder(configured).output(0, 6), isFalse);
        expect(configured.level, 0);
        expect(configured.options, {
          'replaygain': mode,
          'replaygain-fallback': gain,
        });
      }
    },
  );
}
