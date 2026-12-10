import 'package:flutter_test/flutter_test.dart';
import 'package:pure_live/features/multiview/logic/multiview_overlay.dart';
import 'package:pure_live/features/multiview/logic/multiview_session.dart';

void main() {
  test('legacy default stays off with one optional auxiliary and the old software caps', () {
    final config = MultiviewOverlayConfig();
    expect(config.enabled, isFalse);
    expect(config.requestedAuxCount, 1);
    expect(config.valid, isTrue);
    expect(
      [
        for (final cap in [1, 4, 6, 9]) MultiviewOverlayConfig.maxAuxFor(cap),
      ],
      [0, 3, 5, 5],
    );
    expect(config.sharedStyle.shape, MultiviewOverlayShape.rounded);
    expect(config.sharedStyle.scale, .28);
    expect(config.sharedStyle.borderEnabled, isFalse);
  });
  test('portable overlay roundtrips typed appearance without runtime identities', () {
    final config = MultiviewOverlayConfig(
      enabled: true,
      sharedStyle: const MultiviewOverlayStyle(
        shape: MultiviewOverlayShape.circle,
        borderEnabled: true,
        borderArgb: 0xffabcdef,
        opacity: 0.75,
        showBadge: false,
      ),
    );
    expect(MultiviewOverlayConfig.fromJson(config.toJson()), config);
    final defaults = const MultiviewOverlayStyle().toJson();
    expect(defaults.containsKey('opacity'), isFalse);
    expect(defaults.containsKey('showBadge'), isFalse);
    expect(MultiviewOverlayStyle.fromJson(defaults), const MultiviewOverlayStyle());
    final invalid = config.toJson();
    invalid['sharedStyle'] = {...config.sharedStyle.toJson(), 'scale': double.nan};
    expect(MultiviewOverlayConfig.fromJson(invalid), isNull);
    invalid['sharedStyle'] = {...config.sharedStyle.toJson(), 'borderArgb': 1.5};
    expect(MultiviewOverlayConfig.fromJson(invalid), isNull);
    invalid['sharedStyle'] = {...config.sharedStyle.toJson(), 'shape': 'future'};
    expect(MultiviewOverlayConfig.fromJson(invalid), isNull);
    invalid['sharedStyle'] = {...config.sharedStyle.toJson(), 'opacity': 0.1};
    expect(MultiviewOverlayConfig.fromJson(invalid), isNull);
    invalid['sharedStyle'] = {...config.sharedStyle.toJson(), 'showBadge': 'yes'};
    expect(MultiviewOverlayConfig.fromJson(invalid), isNull);
  });
  test('duplicate anchors and bindings cannot silently hide a playing auxiliary', () {
    final config = MultiviewOverlayConfig();
    final slots = config.slots.toList();
    slots[1] = slots[1].copyWith(anchor: slots[0].anchor);
    expect(config.copyWith(slots: slots).valid, isFalse);
    slots[1] = config.slots[1].copyWith(cellIndex: config.slots[0].cellIndex);
    expect(config.copyWith(slots: slots).valid, isFalse);
  });
  test('TV geometry persistence omits live focus and room bindings', () {
    final config = MultiviewOverlayConfig(enabled: true);
    final value = config.toJson(includeBindings: false);
    expect(value.containsKey('mainIndex'), isFalse);
    expect((value['slots']! as List).every((slot) => slot is Map && !slot.containsKey('cellIndex')), isTrue);
    final restored = MultiviewOverlayConfig.fromJson(value)!;
    expect(restored.mainIndex, 0);
    expect(restored.slots.every((slot) => slot.cellIndex == null), isTrue);
    expect(restored.enabled, isTrue);
  });
  test('strict import rejects malformed overlay but old layout and room data still parse', () {
    final old = {
      'layout': 'quad',
      'rooms': [
        {'platform': 'douyu', 'roomId': '1'},
      ],
    };
    expect(multiviewSessionOf(old)!['layout'], 'quad');
    final bad = {
      ...old,
      'overlay': {'v': 1, 'enabled': 'yes'},
    };
    expect(multiviewSessionOf(bad)!['rooms'], old['rooms']);
    expect(() => multiviewSessionOf(bad, strictOverlay: true), throwsFormatException);
    final config = MultiviewOverlayConfig(enabled: true);
    final good = {...old, 'overlay': config.toJson(), 'ownedCellCount': 6};
    expect(multiviewSessionOf(good, strictOverlay: true)!['ownedCellCount'], 6);
  });
}
