import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/danmaku/chat_feed.dart';
import 'package:pure_live/features/live_play/danmaku/chat_list.dart';
import 'package:pure_live/features/translate/translation_engine_status.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/saved_queue_manage.dart';
import 'package:pure_live/shared/translate/chat_translation_support.dart';
import 'package:pure_live/shared/translate/translation_display_zones_card.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_batch_room_picker.dart';

import '../../support.dart';

class _TestSite extends LiveSite {
  new(this.id);
  @override
  final String id;
  @override
  String get name => id;
}

Widget _harness(Widget child, {required AppStrings strings, AppServices? services, bool withTvTheme = false}) {
  final look = const LiveTheme().dark;
  return ProviderScope(
    overrides: [
      if (services != null) appServicesProvider.overrideWithValue(services),
      sitesProvider.overrideWithValue(
        SiteRegistry({
          SiteIds.douyu: () => _TestSite(SiteIds.douyu),
          SiteIds.bilibili: () => _TestSite(SiteIds.bilibili),
        }),
      ),
    ],
    child: LiveUiScope(
      config: LiveUiConfig(strings: strings.ui),
      child: MaterialApp(
        theme: look,
        builder: withTvTheme ? (_, body) => TvTheme(palette: TvPalette.of(look.colorScheme), child: body!) : null,
        home: Scaffold(body: child),
      ),
    ),
  );
}

void main() {
  test('#380/#381: SOOP custom emotes skip MT, substantive notices pass, presence & duplicate SC IDs are guarded', () {
    const soopEmotes = [
      LiveEmote(code: '/고/', url: 'https://example.invalid/go.png'),
      LiveEmote(code: '/업/', url: 'https://example.invalid/up.png'),
      LiveEmote(code: '/꿀잼/', url: 'https://example.invalid/jam.png'),
    ];
    const pureSoop = LiveMessage(
      type: LiveMessageType.chat,
      userName: 'parkhs9705',
      message: '/꿀잼//꿀잼//꿀잼/',
      color: LiveMessageColor.white,
      emotes: soopEmotes,
    );
    expect(cleanLiveChatForTranslation(pureSoop.message, message: pureSoop), isEmpty);
    const mixedSoop = LiveMessage(
      type: LiveMessageType.chat,
      userName: 'parkhs9705',
      message: '안녕 /꿀잼/',
      color: LiveMessageColor.white,
      emotes: soopEmotes,
    );
    expect(cleanLiveChatForTranslation(mixedSoop.message, message: mixedSoop), '안녕');

    const raidNotice = LiveMessage(
      type: LiveMessageType.notice,
      userName: 'System',
      message: 'StreamerA raided with 120 viewers',
      color: LiveMessageColor.white,
    );
    const joinPresence = LiveMessage(
      type: LiveMessageType.notice,
      userName: 'ViewerB',
      message: 'ViewerB entered room',
      color: LiveMessageColor.white,
      data: LiveNoticeKind.presence,
    );
    expect(isTranslatableChatMessage(raidNotice), isTrue);
    expect(isTranslatableChatMessage(joinPresence), isFalse);

    final sc = LiveSuperChatMessage(
      messageId: 'sc-42',
      userName: 'Alice',
      face: '',
      message: 'Great stream!',
      price: 50,
      startTime: DateTime.utc(2026, 12, 31, 12),
      endTime: DateTime.utc(2026, 12, 31, 12, 5),
      backgroundColor: '#1E88E5',
      backgroundBottomColor: '#1565C0',
    );
    expect(superChatPresentationId(sc), 'sc-sc-42');
  });

  testWidgets('#381: ChatLineView renders translated platform notice across bilingual and targetOnly modes', (
    tester,
  ) async {
    final strings = (await tester.runAsync(loadStrings))!;
    final notice = ChatLine.notice(
      const LiveMessage(
        type: LiveMessageType.notice,
        userName: '',
        message: '매니저 공지: 욕설 금지',
        color: LiveMessageColor.white,
      ),
    );
    await tester.pumpWidget(
      _harness(
        Column(
          children: [
            ChatLineView(line: notice, translatedText: '房管公告：禁止辱骂'),
            ChatLineView(line: notice, translatedText: '仅译文房管公告', chatDisplayMode: TranslationDisplayMode.targetOnly),
          ],
        ),
        strings: strings,
      ),
    );
    expect(findWords('매니저 공지: 욕설 금지'), findsOneWidget);
    expect(findWords('房管公告：禁止辱骂'), findsOneWidget);
    expect(findWords('仅译文房管公告'), findsOneWidget);
  });

  testWidgets(
    '#379: 1080p@2x (960x540) TV batch picker shows inline sources & invert D-Pad focus, and clear confirms',
    (tester) async {
      tester.view
        ..physicalSize = const Size(1920, 1080)
        ..devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      final strings = (await tester.runAsync(loadStrings))!;
      final services = (await tester.runAsync(testServices))!;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(services.close);
      });

      final roomA = LiveRoom(platform: SiteIds.douyu, roomId: '9999', nick: 'YYF');
      final roomB = LiveRoom(platform: SiteIds.bilibili, roomId: '224', nick: 'Bili');
      await tester.runAsync(() => services.store.savedRoomQueue.addMany([roomA, roomB]));

      await tester.pumpWidget(
        _harness(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => pickTvStoredRooms(context, sourceRooms: [roomA, roomB]),
              child: const Text('OPEN_TV_PICKER'),
            ),
          ),
          strings: strings,
          services: services,
          withTvTheme: true,
        ),
      );
      await tester.tap(find.text('OPEN_TV_PICKER'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('tv-batch-invert')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      var rotationStopped = false;
      await tester.pumpWidget(
        _harness(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => confirmSavedQueueClear(
                context,
                store: services.store,
                count: 2,
                onStopRotation: () => rotationStopped = true,
              ),
              child: const Text('CLEAR_QUEUE'),
            ),
          ),
          strings: strings,
          services: services,
        ),
      );
      await tester.tap(find.text('CLEAR_QUEUE'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final btn = tester.widget<FilledButton>(find.byKey(const ValueKey('saved-queue-clear-confirm')));
        btn.onPressed!();
        await Future<void>.delayed(const Duration(milliseconds: 30));
      });
      await tester.pumpAndSettle();
      final remaining = (await tester.runAsync(services.store.savedRoomQueue.all))!;
      expect(remaining, isEmpty);
      expect(rotationStopped, isTrue);
    },
  );

  testWidgets('#382: pure-source preset puts all zones in sourceOnly and bypasses desktop Hy-MT requirement', (
    tester,
  ) async {
    final strings = (await tester.runAsync(loadStrings))!;
    final services = (await tester.runAsync(testServices))!;
    late final TranslationHost host;
    await tester.runAsync(() async {
      host = TranslationHost(store: services.store, observeLifecycle: false);
      await host.ready;
    });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() async {
        host.dispose();
        await services.close();
      });
    });

    var latest = const TranslationPreferences(enabled: true, mode: TranslationMode.localOffline);
    await tester.pumpWidget(
      _harness(
        SingleChildScrollView(
          child: TranslationDisplayZonesCard(preferences: latest, onChanged: (next) => latest = next),
        ),
        strings: strings,
        services: services,
      ),
    );
    await tester.tap(find.byKey(const ValueKey('zone-pure-source-preset')));
    await tester.pump();
    expect(latest.needsAnyTextTranslation(), isFalse);
    expect(latest.isPureSourceTranscription(), isTrue);

    await tester.runAsync(
      () => host.updatePreferences(latest.copyWith(inputSource: TranslationInputSource.existingSubtitleOnly)),
    );
    expect(translationConfigurationIssue(host), isNull);

    await tester.runAsync(() => host.setEnabled(enabled: false));
    host.updateViewportOrientation(isLandscape: true);
    await tester.runAsync(
      () => host.updatePreferences(
        latest.copyWith(
          enabled: true,
          displayMode: TranslationDisplayMode.targetOnly,
          inputSource: TranslationInputSource.existingSubtitleOnly,
        ),
      ),
    );
    expect(host.snapshot.activeDisplayMode, TranslationDisplayMode.sourceOnly);
    expect(translationConfigurationIssue(host), isNull);
  });
}
