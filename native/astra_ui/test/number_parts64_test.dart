import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/src/design64/number_parts64.dart';

void main() {
  final parse = NumberParts64.parse;
  final diff = NumberParts64.diff;

  test('integer places survive carries, including grouping boundaries', () {
    final hundred = parse('100');
    expect(hundred.integer.map((p) => p.key), ['int:2', 'int:1', 'int:0']);
    final carry = diff(parse('99'), hundred);
    expect(carry.trend, 1);
    expect(carry.enteredKeys, {'int:2'});
    expect(carry.exitedKeys, isEmpty);
    expect(carry.digitDeltas, {'int:1': 1, 'int:0': 1});

    final thousand = parse('1,000');
    final comma = thousand.integer[1];
    expect(comma.kind, NumberPartKind64.group);
    expect(comma.digit, isNull);
    expect(comma.pos, 3);
    expect(diff(parse('999'), thousand).enteredKeys, {'int:3', 'grp:3'});
    expect(diff(thousand, parse('999')).exitedKeys, {'int:3', 'grp:3'});
    final grouped = parse('1_234\u2009567');
    expect(grouped.integer[1].key, 'grp:6');
    expect(grouped.numericValue, 1234567);
  });

  test('fraction places count from the decimal point', () {
    final parts = parse('12.34');
    expect(parts.decimal, '.');
    expect(parts.fraction.map((p) => p.key), ['frac:0', 'frac:1']);
    expect(parts.fraction.map((p) => p.digit), [3, 4]);
    expect(diff(parts, parse('12.3')).exitedKeys, {'frac:1'});
    expect(parts, parse('12.34'));
    expect(parts.hashCode, parse('12.34').hashCode);
    expect(parts.integer, parse('12.34').integer);
    expect(parts.fraction.clear, throwsUnsupportedError);
  });

  test('keeps affixes, leading zeros and later numbers verbatim', () {
    final speed = parse('-12.5 Mbps');
    expect(speed.raw, '-12.5 Mbps');
    expect(speed.pre, '-');
    expect(speed.numericValue, -12.5);
    expect(speed.post, ' Mbps');
    expect(parse('84%').post, '%');
    expect(parse('1.0万').post, '万');
    expect(parse('2.4亿', numericValue: 240000000).numericValue, 240000000);
    expect(parse('08').integer.map((p) => p.text), ['0', '8']);
    expect(parse('00:42').post, ':42');
    expect(parse('42.').decimal, '.');
    final half = parse('.5');
    expect(half.hasNumber, isTrue);
    expect(half.numericValue, 0.5);
    for (final text in ['', '—']) {
      final placeholder = parse(text);
      expect(placeholder.raw, text);
      expect(placeholder.hasNumber, isFalse);
      expect(placeholder.numericValue, isNull);
      expect(diff(placeholder, speed).shouldInstantReplace, isTrue);
      expect(diff(speed, placeholder).shouldInstantReplace, isTrue);
    }
  });

  test('wheel follows the trend or takes the shortest neutral path', () {
    final delta = NumberParts64.digitDelta;
    expect(delta(8, 2, 1), 4);
    expect(delta(2, 8, -1), -4);
    expect(delta(9, 1, 0), 2);
    expect(delta(1, 9, 0), -2);
    expect(delta(3, 3, -1), 0);
    expect(diff(parse('8'), parse('2')).trend, -1);
    expect(diff(parse('8'), parse('08')).trend, 0);
    final forced = diff(parse('8'), parse('2'), trendOverride: 9);
    expect(forced.trend, 1);
    expect(forced.digitDeltas, {'int:0': 4});
  });

  test('unit changes replace immediately, signs and padding do not', () {
    for (final (before, after) in [
      ('9,999', '1.0万'),
      ('999 KB/s', '1.0 MB/s'),
      ('¥5', r'$5'),
    ]) {
      final change = diff(parse(before), parse(after));
      expect(change.unitChanged, isTrue);
      expect(change.shouldInstantReplace, isTrue);
      expect(change.digitDeltas, isEmpty);
    }
    expect(diff(parse('-5'), parse('5')).shouldInstantReplace, isFalse);
    expect(diff(parse('+5 %'), parse('6%')).unitChanged, isFalse);
  });

  test('throttle coalesces to one deadline and honors lifecycle controls', () {
    var now = DateTime.utc(2026);
    final emitted = <int?>[];
    final timers = <_Timer>[];
    final throttle = NumberThrottle64<int?>(
      onEmit: emitted.add,
      now: () => now,
      createTimer: (delay, callback) {
        final timer = _Timer(delay, callback);
        timers.add(timer);
        return timer;
      },
    );
    throttle.add(1);
    now = now.add(const Duration(milliseconds: 100));
    throttle.add(2);
    now = now.add(const Duration(milliseconds: 100));
    throttle.add(3);
    expect(emitted, [1]);
    expect(throttle.hasPending, isTrue);
    expect(timers.single.delay.inMilliseconds, 200);
    now = now.add(const Duration(milliseconds: 100));
    timers.single.fire();
    expect(emitted, [1, 3]);
    expect(throttle.hasPending, isFalse);
    throttle.add(null);
    expect(timers.last.delay.inMilliseconds, 300);
    throttle.flush();
    expect(timers.last.isActive, isFalse);
    expect(emitted, [1, 3, null]);
    throttle.add(4);
    throttle.cancel();
    expect(timers.last.isActive, isFalse);
    throttle.flush();
    now = now.add(const Duration(milliseconds: 300));
    throttle.add(5);
    throttle.add(6);
    throttle.dispose();
    expect(timers.last.isActive, isFalse);
    expect(throttle.isDisposed, isTrue);
    expect(throttle.hasPending, isFalse);
    throttle.add(7);
    throttle.flush();
    expect(emitted, [1, 3, null, 5]);
  });
}

class _Timer implements Timer {
  _Timer(this.delay, this.callback);
  final Duration delay;
  final void Function() callback;

  @override
  bool isActive = true;
  @override
  int tick = 0;
  @override
  void cancel() => isActive = false;

  void fire() {
    if (!isActive) return;
    isActive = false;
    tick++;
    callback();
  }
}
