import 'package:live_core/live_core.dart';
import 'package:test/test.dart';

class _Recipe implements LiveInputRecipe {
  const new();
  @override
  String get identity => 'fixture-input';
}

void main() {
  const location = 'https://media.example/test.m3u8';
  const tier = LivePlayQuality(quality: '蓝光', id: 400, data: 400, codec: 'avc', gateway: true, manualOnly: true);
  test('source provenance survives every resolution normalization route and preserves codec hints', () {
    final cases = [
      LivePlayUrlResolution(urls: const [' $location '], gateway: true),
      LivePlayUrlResolution.lines(const [LivePlayLine(' $location ', requestedCodec: 'hevc')], gateway: true),
      LivePlayUrlResolution.withSourcePolicies(urls: const [location], sourceQueryPolicies: const {}, gateway: true),
      const LivePlayUrlResolution.owned(input: _Recipe(), gateway: true),
    ];
    for (final input in cases) {
      expect(input.normalized().gateway, isTrue);
    }
    expect(cases[1].normalized().lines.single.requestedCodec, 'hevc');
  });
  test('ordinary source clears a previous gateway flag even at the exact same tier', () {
    final resolution = LivePlayUrlResolution(urls: const [location], appliedQualityData: 400);
    final applied = resolveAppliedPlayQuality(qualities: const [tier], requested: tier, resolution: resolution);
    final served = resolveServedPlayQuality(
      platform: SiteIds.bilibili,
      qualities: const [tier],
      requested: tier,
      resolution: resolution,
    );
    for (final value in [applied, served]) {
      expect(value.gateway, isFalse);
      expect(value.manualOnly, isTrue);
      expect(value.codec, 'avc');
      expect(value.selectionId, 400);
    }
  });
  test('gateway still names an actual served tier absent from discovery before adding provenance', () {
    final resolution = LivePlayUrlResolution(urls: const [location], appliedQualityData: 10000, gateway: true);
    final served = resolveServedPlayQuality(
      platform: SiteIds.bilibili,
      qualities: const [tier],
      requested: tier,
      resolution: resolution,
    );
    expect(served.quality, '原画');
    expect(served.selectionId, 10000);
    expect(served.gateway, isTrue);
    expect(served.isPlaybackUnconfirmed, isFalse);
  });
}
