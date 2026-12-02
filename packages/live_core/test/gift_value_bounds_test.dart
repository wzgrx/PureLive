import 'package:live_core/live_core.dart';
import 'package:test/test.dart';

void main() {
  test('gift monetary products never wrap or fabricate a huge amount', () {
    const gift = LiveGift(name: 'generated', unitPrice: 10000000);
    expect(giftValueOfCount(gift, 1000000000000), isNull);
    expect(giftValueOfCount(gift, -1), isNull);
    expect(giftValueOfCount(const LiveGift(name: 'generated', unitPrice: -1), 2), isNull);
  });

  test('proportional value avoids overflow even when its final result is small', () {
    const gift = LiveGift(name: 'generated', count: 1000000000000, totalValue: 1000000000000);
    expect(giftValueOfCount(gift, 1000000000000), 1000000000000);
    expect(giftValueOfCount(const LiveGift(name: 'generated', count: 2, totalValue: 5), 3), 8);
    expect(giftValueOfCount(const LiveGift(name: 'generated', unitPrice: 0), 1000000000000), 0);
  });
}
