import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/settings/appearance_pages.dart';
import 'package:pure_live/i18n/i18n.dart';

import '../../support.dart';
import 'settings_harness.dart';

void main() {
  setUpAll(loadStrings);

  testWidgets('duration and one scroll choice persist independently and hidden targets retain their choice', (
    tester,
  ) async {
    await withPlatform(TargetPlatform.windows, () async {
      final h = await pumpSettings(tester, page: const RoomCardSettingsPage());
      final preview = tester.widget<LiveRoomCard>(find.byKey(const ValueKey('settings-room-card-preview')));
      expect(preview.data.anchorName.length, greaterThan(10));
      expect(
        preview.data.durationLabel,
        i18n(
          'room_live',
          args: {
            'duration': i18n('duration_hours', args: {'h': '12', 'm': '59'}),
          },
        ),
      );
      expect(preview.appearance.showLiveDuration, isFalse);
      expect(preview.appearance.textScrollTarget, RoomCardTextScrollTarget.none);
      await tapSettings(tester, find.byKey(const ValueKey('settings-room-card-duration')));
      expect(h.settings.get(Settings.roomCardDesktopConfig), containsPair('showLiveDuration', true));
      await tapSettings(tester, find.byKey(const ValueKey('settings-room-card-text-scroll-duration')));
      expect(h.settings.get(Settings.roomCardDesktopConfig), containsPair('showLiveDuration', true));
      expect(h.settings.get(Settings.roomCardDesktopConfig), containsPair('textScrollTarget', 'duration'));
      await tapSettings(tester, find.byKey(const ValueKey('settings-room-card-duration')));
      expect(h.settings.get(Settings.roomCardDesktopConfig), containsPair('showLiveDuration', false));
      expect(h.settings.get(Settings.roomCardDesktopConfig), containsPair('textScrollTarget', 'duration'));
      expect(
        tester
            .widget<SettingsChipsRow<RoomCardTextScrollTarget>>(
              find.byKey(const ValueKey('settings-room-card-text-scroll')),
            )
            .subtitle,
        i18n('room_card_text_scroll_hidden_subtitle'),
      );
      await tapSettings(tester, find.byKey(const ValueKey('settings-room-card-duration')));
      expect(h.settings.get(Settings.roomCardDesktopConfig), containsPair('showLiveDuration', true));
      expect(h.settings.get(Settings.roomCardDesktopConfig), containsPair('textScrollTarget', 'duration'));
      await tapSettings(tester, find.byKey(const ValueKey('settings-room-card-duration')));
      await tapSettings(tester, find.byKey(const ValueKey('settings-room-card-mobile')));
      expect(h.settings.get(Settings.roomCardMobileConfig), isEmpty);
      final mobilePreview = tester.widget<LiveRoomCard>(find.byKey(const ValueKey('settings-room-card-preview')));
      expect(mobilePreview.appearance.showLiveDuration, isFalse);
      expect(mobilePreview.appearance.textScrollTarget, RoomCardTextScrollTarget.none);
      await tapSettings(tester, find.byKey(const ValueKey('settings-room-card-text-scroll-anchorName')));
      await tapSettings(tester, find.byKey(const ValueKey('settings-room-card-anchor')));
      expect(h.settings.get(Settings.roomCardMobileConfig), containsPair('showAnchorName', false));
      expect(h.settings.get(Settings.roomCardMobileConfig), containsPair('textScrollTarget', 'anchorName'));
      await tapSettings(tester, find.byKey(const ValueKey('settings-room-card-anchor')));
      expect(h.settings.get(Settings.roomCardMobileConfig), containsPair('textScrollTarget', 'anchorName'));
      await tapSettings(tester, find.byKey(const ValueKey('settings-room-card-text-scroll-none')));
      // Returning to the exact standard preset intentionally stores no overrides.
      expect(h.settings.get(Settings.roomCardMobileConfig), isEmpty);
      expect(h.settings.get(Settings.roomCardMobilePreset), 'normal');
      expect(
        tester
            .widget<LiveRoomCard>(find.byKey(const ValueKey('settings-room-card-preview')))
            .appearance
            .textScrollTarget,
        RoomCardTextScrollTarget.none,
      );
      await tapSettings(tester, find.byKey(const ValueKey('settings-room-card-text-scroll-anchorName')));
      await tapSettings(tester, find.byKey(const ValueKey('settings-room-card-desktop')));
      expect(h.settings.get(Settings.roomCardDesktopConfig), containsPair('showLiveDuration', false));
      expect(h.settings.get(Settings.roomCardDesktopConfig), containsPair('textScrollTarget', 'duration'));
      await tapSettings(tester, find.byKey(const ValueKey('settings-room-card-reset')));
      await tapSettings(tester, find.byKey(const ValueKey('settings-confirm')));
      expect(h.settings.get(Settings.roomCardDesktopConfig), isEmpty);
      expect(h.settings.get(Settings.roomCardDesktopPreset), 'normal');
      final resetPreview = tester.widget<LiveRoomCard>(find.byKey(const ValueKey('settings-room-card-preview')));
      expect(resetPreview.appearance.showLiveDuration, isFalse);
      expect(resetPreview.appearance.textScrollTarget, RoomCardTextScrollTarget.none);
      expect(h.settings.get(Settings.roomCardMobileConfig), isNotEmpty);
    });
  });

  for (final (width, height, scale) in [(320.0, 720.0, 1.5), (852.0, 393.0, 2.0)]) {
    testWidgets('card content choices remain reachable at $width and scale $scale', (tester) async {
      await pumpSettings(
        tester,
        width: width,
        height: height,
        textScale: scale,
        dark: true,
        page: const RoomCardSettingsPage(),
      );
      await tapSettings(tester, find.byKey(const ValueKey('settings-room-card-duration')));
      for (final target in RoomCardTextScrollTarget.values) {
        await tapSettings(tester, find.byKey(ValueKey('settings-room-card-text-scroll-${target.name}')));
        expect(
          tester
              .widget<SettingsChipsRow<RoomCardTextScrollTarget>>(
                find.byKey(const ValueKey('settings-room-card-text-scroll')),
              )
              .selected,
          target,
        );
        expect(tester.takeException(), isNull);
      }
    });
  }
}
