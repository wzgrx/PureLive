import 'package:flutter_test/flutter_test.dart';
import 'package:pure_live/platform/offline_hymt_cpu_guard.dart';

void main() {
  test('accepts complete x64 flags with varying whitespace and order', () {
    expect(hasLinuxX64Avx2Support('processor : 0\nflags\t: fma  avx2 sse4_2\tf16c\n'), isTrue);
  });

  test('requires each feature as a distinct token on a flags line', () {
    for (final flags in ['avx fma f16c', 'avx2 fma4 f16c', 'avx2 fma']) {
      expect(hasLinuxX64Avx2Support('flags : $flags'), isFalse, reason: flags);
    }
    expect(hasLinuxX64Avx2Support('model name : avx2 fma f16c'), isFalse);
  });

  test('rejects a processor missing AVX2 even if another supports it', () {
    expect(hasLinuxX64Avx2Support('flags : avx2 fma f16c\nflags : avx fma f16c'), isFalse);
  });
}
