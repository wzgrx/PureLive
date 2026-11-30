import 'package:live_core/src/sites/twitch/twitch_api.dart';
import 'package:live_core/src/video_codecs.dart';
import 'package:test/test.dart';

void main() {
  group('VideoCodecs', () {
    test('of reads the setting names and the model names', () {
      expect(VideoCodecs.of('h264'), 'avc');
      expect(VideoCodecs.of('avc'), 'avc');
      expect(VideoCodecs.of('h265'), 'hevc');
      expect(VideoCodecs.of('hevc'), 'hevc');
      expect(VideoCodecs.of('av1'), 'av1');
      expect(VideoCodecs.of('vp9'), 'vp9');
      expect(VideoCodecs.of('vp8'), 'vp8');
      expect(VideoCodecs.of('auto'), isNull);
      expect(VideoCodecs.of('unknown'), isNull);
    });

    test('normalize folds case and separators, and rejects unknown names', () {
      expect(VideoCodecs.normalize('H.265'), 'hevc');
      expect(VideoCodecs.normalize(' h264 '), 'avc');
      expect(VideoCodecs.normalize('AV01'), 'av1');
      expect(VideoCodecs.normalize('VP09'), 'vp9');
      expect(VideoCodecs.normalize('avc1'), 'avc');
      expect(VideoCodecs.normalize(''), isNull);
      expect(VideoCodecs.normalize(null), isNull);
      expect(VideoCodecs.normalize('h266'), isNull);
    });

    test('matches keeps auto, ignores unknown lines, and compares real codecs', () {
      expect(VideoCodecs.matches('hevc', VideoCodecs.auto), isTrue);
      expect(VideoCodecs.matches(null, VideoCodecs.auto), isTrue);
      expect(VideoCodecs.matches('h265', VideoCodecs.h265), isTrue);
      expect(VideoCodecs.matches('H.265', VideoCodecs.h265), isTrue);
      expect(VideoCodecs.matches('h264', VideoCodecs.h265), isFalse);
      expect(VideoCodecs.matches(null, VideoCodecs.h264), isFalse);
      expect(VideoCodecs.matches('unknown', VideoCodecs.av1), isFalse);
    });

    test('knownOther only moves known codecs other than the preference', () {
      expect(VideoCodecs.knownOther('h264', VideoCodecs.auto), isFalse);
      expect(VideoCodecs.knownOther(null, VideoCodecs.h264), isFalse);
      expect(VideoCodecs.knownOther('unknown', VideoCodecs.h264), isFalse);
      expect(VideoCodecs.knownOther('hevc', VideoCodecs.h264), isTrue);
      expect(VideoCodecs.knownOther('av1', VideoCodecs.h265), isTrue);
      expect(VideoCodecs.knownOther('avc', VideoCodecs.h264), isFalse);
    });
  });

  group('Twitch supported_codecs', () {
    test('preferH264 keeps H.264 alone whatever the new choice says', () {
      expect(TwitchApi.supportedCodecs(preferH264: true, preferredCodec: 'av1'), TwitchApi.h264Codecs);
    });

    test('auto keeps the web player order, limited to what the engine decodes', () {
      expect(TwitchApi.supportedCodecs(preferH264: false), 'av1,h265,h264');
      expect(TwitchApi.supportedCodecs(preferH264: false, codecs: {'avc', 'av1'}), 'av1,h264');
      expect(TwitchApi.supportedCodecs(preferH264: false, codecs: {'avc'}), 'h264');
      expect(TwitchApi.supportedCodecs(preferH264: false, codecs: {'hevc'}), 'h265,h264');
    });

    test('the chosen codec goes first and is not repeated', () {
      expect(TwitchApi.supportedCodecs(preferH264: false, preferredCodec: 'h265'), 'h265,av1,h264');
      expect(TwitchApi.supportedCodecs(preferH264: false, preferredCodec: 'av1'), 'av1,h265,h264');
      expect(TwitchApi.supportedCodecs(preferH264: false, preferredCodec: 'h264'), 'av1,h265,h264');
      expect(TwitchApi.supportedCodecs(preferH264: false, preferredCodec: 'vp9'), 'av1,h265,h264');
    });

    test('a choice the engine cannot decode falls back to the remaining order', () {
      expect(TwitchApi.supportedCodecs(preferH264: false, preferredCodec: 'h265', codecs: {'avc', 'av1'}), 'av1,h264');
      expect(TwitchApi.supportedCodecs(preferH264: false, preferredCodec: 'av1', codecs: {'avc'}), 'h264');
      expect(TwitchApi.supportedCodecs(preferH264: false, preferredCodec: 'h264', codecs: {'hevc'}), 'h265,h264');
    });
  });
}
