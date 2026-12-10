import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_ui/live_ui.dart';

void main() {
  group('RoomCardLayoutMetrics', () {
    test('unified height calculator matches LiveRoomCardMetrics and grows with font settings', () {
      final normal = RoomCardLayoutMetrics.gridMainAxisExtent(
        itemWidth: 320,
        appearance: RoomCardAppearance.standard,
        dense: false,
      );
      expect(normal, 320 * 9 / 16 + 72);
      expect(LiveRoomCardMetrics.extent(itemWidth: 320, dense: false), normal);
      final large = RoomCardLayoutMetrics.gridMainAxisExtent(
        itemWidth: 320,
        appearance: RoomCardAppearance.standard,
        dense: false,
        fontSizes: const LiveFontSizes(bodyMedium: 26, titleMedium: 30),
      );
      expect(large, 320 * 9 / 16 + 96);
      expect(
        RoomCardLayoutMetrics.compactHeight(
          appearance: RoomCardAppearance.compact.copyWith(showLiveDuration: false),
          dense: true,
          hasAction: true,
        ),
        48 + 16,
      );
    });

    test('duration reserves a clean caption metadata line in both compact and cover layouts', () {
      const scaler = TextScaler.linear(2);
      for (final showName in [false, true]) {
        final compact = RoomCardAppearance.compact.copyWith(showAnchorName: showName, showLiveDuration: true);
        final withDuration = RoomCardLayoutMetrics.compactHeight(appearance: compact, dense: false, textScaler: scaler);
        final withoutDuration = RoomCardLayoutMetrics.compactHeight(
          appearance: compact.copyWith(showLiveDuration: false),
          dense: false,
          textScaler: scaler,
        );
        expect(withDuration, greaterThan(withoutDuration));
        final cover = compact.copyWith(layout: RoomCardLayout.cover);
        double coverHeight(RoomCardAppearance appearance) => RoomCardLayoutMetrics.gridMainAxisExtent(
          itemWidth: 188,
          appearance: appearance,
          dense: false,
          textScaler: scaler,
        );
        expect(coverHeight(cover), greaterThan(coverHeight(cover.copyWith(showLiveDuration: false))));
      }
    });
  });

  group('RoomCardAppearance', () {
    test('round-trips and matches its presets', () {
      for (final preset in [RoomCardPreset.compact, RoomCardPreset.standard, RoomCardPreset.detailed]) {
        final appearance = RoomCardAppearance.fromPreset(preset);
        expect(appearance.showLiveDuration, isFalse);
        expect(appearance.textScrollTarget, RoomCardTextScrollTarget.none);
        expect(RoomCardAppearance.fromJson(appearance.toJson()), appearance);
        expect(RoomCardAppearance.presetOf(appearance), preset);
      }
      expect(RoomCardAppearance.presetOf(RoomCardAppearance.standard.copyWith(cornerRadius: 3)), RoomCardPreset.custom);
      expect(
        RoomCardAppearance.presetOf(RoomCardAppearance.standard.copyWith(showLiveDuration: true)),
        RoomCardPreset.custom,
      );
      expect(
        RoomCardAppearance.presetOf(
          RoomCardAppearance.standard.copyWith(textScrollTarget: RoomCardTextScrollTarget.anchorName),
        ),
        RoomCardPreset.custom,
      );
      expect(RoomCardAppearance.standard.copyWith(cornerRadius: 99).cornerRadius, 32);
      expect(
        RoomCardAppearance.standard.withPlatformBadgeMode(RoomCardPlatformBadgeMode.always).platformBadgeMode,
        RoomCardPlatformBadgeMode.always,
      );
    });

    test('old configurations hide duration and do not scroll; explicit choices round-trip', () {
      final old = RoomCardAppearance.fromJson(const {'cornerRadius': 8});
      expect(old.showLiveDuration, isFalse);
      expect(old.textScrollTarget, RoomCardTextScrollTarget.none);
      final custom = old.copyWith(showLiveDuration: true, textScrollTarget: RoomCardTextScrollTarget.duration);
      expect(custom, isNot(old));
      expect(RoomCardAppearance.presetOf(custom), RoomCardPreset.custom);
      expect(custom.toJson(), containsPair('showLiveDuration', true));
      expect(custom.toJson(), containsPair('textScrollTarget', 'duration'));
      final restored = RoomCardAppearance.fromJson(custom.toJson(), strict: true);
      expect(restored, custom);
      expect(restored.hashCode, custom.hashCode);
      expect(old.copyWith(textScrollTarget: RoomCardTextScrollTarget.anchorName), isNot(old));
    });

    test('bad modern fields use the fallback locally and are refused by strict imports', () {
      final fallback = RoomCardAppearance.standard.copyWith(
        showLiveDuration: false,
        textScrollTarget: RoomCardTextScrollTarget.anchorName,
      );
      for (final json in <Map<String, dynamic>>[
        {'showLiveDuration': 'false'},
        {'showLiveDuration': null},
        {'textScrollTarget': true},
        {'textScrollTarget': null},
        {'textScrollTarget': 'both'},
        {'textScrollTarget': 'anchorname'},
      ]) {
        expect(RoomCardAppearance.fromJson(json, fallback: fallback), fallback);
        expect(() => RoomCardAppearance.fromJson(json, fallback: fallback, strict: true), throwsFormatException);
      }
    });

    test("reads 3.x's older keys", () {
      final read = RoomCardAppearance.fromJson(const {
        'showAsListTile': true,
        'showPlatform': true,
        'showSubtitle': false,
        'showRecordBadge': false,
        'cardBorderRadius': 8,
      });
      expect(read.layout, RoomCardLayout.compact);
      expect(read.showPlatformBadge, isTrue);
      expect(read.automaticPlatformBadge, isFalse);
      expect(read.showAnchorName, isFalse);
      expect(read.showReplayBadge, isFalse);
      expect(read.cornerRadius, 8);
    });

    test('repairs the 3.1.4 compact snapshot; strict imports reject bad values', () {
      final snapshot = {
        'showAvatar': false,
        'showAnchorName': false,
        'showPlatformBadge': false,
        'automaticPlatformBadge': false,
        'showAudience': true,
        'showReplayBadge': true,
        'cornerRadius': 12,
      };
      expect(RoomCardAppearance.fromJson(snapshot, fallback: RoomCardAppearance.compact), RoomCardAppearance.compact);
      final modern = {...snapshot, 'showLiveDuration': true, 'textScrollTarget': 'duration'};
      final repaired = RoomCardAppearance.fromJson(modern, fallback: RoomCardAppearance.compact, strict: true);
      expect(repaired.showAvatar, isTrue);
      expect(repaired.showAnchorName, isTrue);
      expect(repaired.showLiveDuration, isTrue);
      expect(repaired.textScrollTarget, RoomCardTextScrollTarget.duration);
      expect(
        () => RoomCardAppearance.fromJson(
          {...snapshot, 'textScrollTarget': 'both'},
          fallback: RoomCardAppearance.compact,
          strict: true,
        ),
        throwsFormatException,
      );
      expect(() => RoomCardAppearance.fromJson(const {'layout': 'grid'}, strict: true), throwsFormatException);
      expect(RoomCardAppearance.fromJson(const {'layout': 'grid'}).layout, RoomCardLayout.cover);
    });
  });
}
