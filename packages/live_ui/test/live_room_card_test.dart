import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';

const _live = RoomCardData(
  platformId: 'douyu',
  platformName: '斗鱼',
  title: 'A rather long broadcast title that does not fit',
  anchorName: 'Streamer',
  isLive: true,
  audience: RoomAudience(kind: RoomAudienceKind.popularity, value: '84.7万'),
);

Widget _host(Widget child, {double width = 188, ThemeData? theme}) => MaterialApp(
  theme: theme ?? const LiveTheme(primaryColor: Colors.blue).light,
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: width, child: child),
    ),
  ),
);

Finder _field(String key) => find.byKey(ValueKey(key));

Finder _fieldText(String key) => find.descendant(of: _field(key), matching: find.byType(Text));

Text _label(WidgetTester tester, String key) => tester.widget<Text>(_fieldText(key));

Widget _scaledCard(Widget child, {double width = 188, double scale = 1}) => _host(
  MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(scale)),
    child: child,
  ),
  width: width,
);

Future<void> _advanceMarquee(WidgetTester tester) async {
  for (var frame = 0; frame < 4; frame++) {
    await tester.pump(const Duration(seconds: 1));
  }
}

void main() {
  for (final scale in [1.0, 1.5, 2.0]) {
    testWidgets('issue282 preserves both the full name budget and a separate visible duration at scale $scale', (
      tester,
    ) async {
      const data = RoomCardData(
        platformId: 'douyu',
        title: '这是一个需要完整标题行宽度的直播间标题',
        anchorName: 'A very long streamer name that occupies the entire row',
        durationLabel: '已播 12 小时 59 分',
      );
      await tester.pumpWidget(
        _host(
          MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: LiveRoomCard(data: data, appearance: RoomCardAppearance.standard.copyWith(showLiveDuration: true)),
          ),
          width: 188,
        ),
      );
      final duration = tester.getRect(find.byKey(const ValueKey('room-card-duration')));
      final name = tester.getRect(find.byKey(const ValueKey('room-card-anchor-name')));
      final card = tester.getRect(find.byType(LiveRoomCard));
      final title = tester.getRect(_field('room-card-title'));
      final cover = tester.getRect(find.byType(AspectRatio).first);
      expect(name.width, greaterThanOrEqualTo(card.width - 64));
      expect(name.left, closeTo(title.left, 0.5));
      expect(name.right, closeTo(title.right, 0.5));
      // Wave 1 (BR-030/BR-112): live duration sits in the caption metadata line below the cover.
      expect(duration.top, greaterThanOrEqualTo(cover.bottom));
      expect(duration.bottom, lessThanOrEqualTo(card.bottom));
      expect(duration.left, closeTo(name.left, 0.5));
      expect(duration.overlaps(name), isFalse);
      expect(duration.width, greaterThan(0));
      expect(tester.takeException(), isNull);
    });
  }
  group('A09.15 independent card duration and overflow targets', () {
    const timed = RoomCardData(
      platformId: 'douyu',
      title: '直播标题很长但不能随着名称或时长一起滚动',
      anchorName: '这是一个很长很长而且需要完整可用空间的主播名称',
      durationLabel: '已播 12 小时 59 分',
      isLive: true,
      audience: RoomAudience(kind: RoomAudienceKind.popularity, value: '987.6万'),
    );

    testWidgets('the default card does not opt in duration even with reliable data', (tester) async {
      await tester.pumpWidget(_scaledCard(const LiveRoomCard(data: timed)));
      expect(_field('room-card-duration'), findsNothing);
      final card = tester.getRect(find.byType(LiveRoomCard));
      final name = tester.getRect(_field('room-card-anchor-name'));
      final title = tester.getRect(_field('room-card-title'));
      expect(name.width, greaterThanOrEqualTo(card.width - 64));
      expect(name.left, closeTo(title.left, 0.5));
      expect(name.right, closeTo(title.right, 0.5));
      expect(find.descendant(of: _field('room-card-anchor-name'), matching: find.byType(Transform)), findsNothing);
      expect(tester.takeException(), isNull);
    });

    for (final (preset, appearance) in [
      ('standard', RoomCardAppearance.standard),
      ('compact', RoomCardAppearance.compact),
      ('detailed', RoomCardAppearance.detailed),
    ]) {
      testWidgets('$preset preset defaults hide duration and preserve the full static name', (tester) async {
        expect(appearance.showLiveDuration, isFalse);
        expect(appearance.textScrollTarget, RoomCardTextScrollTarget.none);
        await tester.pumpWidget(_scaledCard(LiveRoomCard(data: timed, appearance: appearance)));
        expect(
          _field('room-card-duration'),
          findsNothing,
          reason: 'Reliable duration data does not opt in the setting.',
        );
        final card = tester.getRect(find.byType(LiveRoomCard));
        final title = tester.getRect(_field('room-card-title'));
        final name = tester.getRect(_field('room-card-anchor-name'));
        final titleBefore = tester.getTopLeft(_fieldText('room-card-title'));
        final nameBefore = tester.getTopLeft(_fieldText('room-card-anchor-name'));
        expect(name.width, greaterThanOrEqualTo(card.width - 64));
        expect(name.left, closeTo(title.left, 0.5));
        expect(name.right, closeTo(title.right, 0.5));
        await _advanceMarquee(tester);
        expect(tester.getTopLeft(_fieldText('room-card-title')), titleBefore);
        expect(tester.getTopLeft(_fieldText('room-card-anchor-name')), nameBefore);
        for (final key in ['room-card-title', 'room-card-anchor-name']) {
          expect(find.descendant(of: _field(key), matching: find.byType(Transform)), findsNothing);
        }
        expect(tester.takeException(), isNull);
      });
    }

    for (final layout in RoomCardLayout.values) {
      for (final target in RoomCardTextScrollTarget.values) {
        testWidgets('$layout $target stays idle at rest and moves only its selected overflowing field on hover', (
          tester,
        ) async {
          final appearance = RoomCardAppearance.standard.copyWith(
            layout: layout,
            textScrollTarget: target,
            showLiveDuration: true,
          );
          await tester.pumpWidget(_scaledCard(LiveRoomCard(data: timed, appearance: appearance)));
          final keys = ['room-card-title', 'room-card-anchor-name', 'room-card-duration'];
          final before = {for (final key in keys) key: tester.getTopLeft(_fieldText(key))};
          final bounds = {for (final key in keys) key: tester.getRect(_field(key))};
          // Idle cards never run marquee timers.
          await _advanceMarquee(tester);
          for (final key in keys) {
            expect(tester.getTopLeft(_fieldText(key)), before[key], reason: 'Idle card stays still: $key');
          }
          // Hovering activates marquee on the selected overflowing field only.
          final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
          addTearDown(mouse.removePointer);
          await mouse.addPointer(location: Offset.zero);
          await mouse.moveTo(tester.getCenter(find.byType(LiveRoomCard)));
          await tester.pump();
          await _advanceMarquee(tester);
          final selected = switch (target) {
            RoomCardTextScrollTarget.none => null,
            RoomCardTextScrollTarget.anchorName => 'room-card-anchor-name',
            RoomCardTextScrollTarget.duration => 'room-card-duration',
          };
          for (final key in keys) {
            expect(tester.getRect(_field(key)), bounds[key], reason: 'The field bounds stay still: $key');
            if (key == selected) {
              expect(tester.getTopLeft(_fieldText(key)).dx, lessThan(before[key]!.dx - 2));
            } else {
              expect(tester.getTopLeft(_fieldText(key)), before[key], reason: 'Unselected sibling stays still: $key');
              expect(find.descendant(of: _field(key), matching: find.byType(Transform)), findsNothing);
            }
          }
          await mouse.moveTo(const Offset(500, 500));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('$layout TimeOff does not retarget scrolling or hide the name', (tester) async {
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: const Offset(500, 500));
        for (final target in RoomCardTextScrollTarget.values) {
          final appearance = RoomCardAppearance.standard.copyWith(
            layout: layout,
            showLiveDuration: false,
            textScrollTarget: target,
          );
          await tester.pumpWidget(_scaledCard(LiveRoomCard(data: timed, appearance: appearance)));
          expect(_field('room-card-duration'), findsNothing);
          final before = tester.getTopLeft(_fieldText('room-card-anchor-name'));
          await mouse.moveTo(tester.getCenter(find.byType(LiveRoomCard)));
          await tester.pump();
          await _advanceMarquee(tester);
          if (target == RoomCardTextScrollTarget.anchorName) {
            expect(tester.getTopLeft(_fieldText('room-card-anchor-name')).dx, lessThan(before.dx - 2));
          } else {
            expect(tester.getTopLeft(_fieldText('room-card-anchor-name')), before);
            expect(
              find.descendant(of: _field('room-card-anchor-name'), matching: find.byType(Transform)),
              findsNothing,
            );
          }
          await mouse.moveTo(const Offset(500, 500));
          await tester.pump();
          expect(appearance.textScrollTarget, target);
          expect(_field('room-card-title'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      });
    }

    testWidgets('short names do not scroll just because the duration overflows', (tester) async {
      const short = RoomCardData(platformId: 'douyu', title: '直播', anchorName: '短名', durationLabel: '已播 12 小时 59 分');
      await tester.pumpWidget(
        _scaledCard(
          LiveRoomCard(
            data: short,
            appearance: RoomCardAppearance.standard.copyWith(
              textScrollTarget: RoomCardTextScrollTarget.anchorName,
              showLiveDuration: true,
            ),
          ),
        ),
      );
      final before = tester.getTopLeft(_fieldText('room-card-anchor-name'));
      await _advanceMarquee(tester);
      expect(tester.getTopLeft(_fieldText('room-card-anchor-name')), before);
      for (final key in ['room-card-title', 'room-card-anchor-name', 'room-card-duration']) {
        expect(find.descendant(of: _field(key), matching: find.byType(Transform)), findsNothing);
      }
      expect(tester.takeException(), isNull);
    });

    for (final title in [
      'A very long streamer name that needs scrolling',
      'A VERY LONG STREAMER NAME THAT NEEDS SCROLLING',
    ]) {
      testWidgets('the actual name in the title scrolls instead of its introduction: $title', (tester) async {
        final data = RoomCardData(
          platformId: 'picarto',
          title: title,
          anchorName: 'A very long streamer name that needs scrolling',
          introLine: '简短的频道简介',
          durationLabel: '已播 12 小时 59 分',
        );
        await tester.pumpWidget(
          _scaledCard(
            LiveRoomCard(
              data: data,
              appearance: RoomCardAppearance.standard.copyWith(
                textScrollTarget: RoomCardTextScrollTarget.anchorName,
                showLiveDuration: true,
              ),
            ),
          ),
        );
        final titleBefore = tester.getTopLeft(_fieldText('room-card-title'));
        final introBefore = tester.getTopLeft(_fieldText('room-card-anchor-name'));
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getCenter(find.byType(LiveRoomCard)));
        await tester.pump();
        await _advanceMarquee(tester);
        expect(tester.getTopLeft(_fieldText('room-card-title')).dx, lessThan(titleBefore.dx - 2));
        expect(tester.getTopLeft(_fieldText('room-card-anchor-name')), introBefore);
        expect(find.descendant(of: _field('room-card-anchor-name'), matching: find.byType(Transform)), findsNothing);
        expect(find.descendant(of: _field('room-card-duration'), matching: find.byType(Transform)), findsNothing);
        expect(_label(tester, 'room-card-anchor-name').data, data.introLine);
        await mouse.moveTo(const Offset(500, 500));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('narrow/large-text cards keep distinct name, duration and audience regions', (tester) async {
      for (final (width, scale) in [(188.0, 1.0), (188.0, 1.5), (188.0, 2.0), (480.0, 1.5)]) {
        for (final layout in RoomCardLayout.values) {
          for (final visible in [true, false]) {
            await tester.pumpWidget(
              _scaledCard(
                LiveRoomCard(
                  data: timed,
                  appearance: RoomCardAppearance.standard.copyWith(layout: layout, showLiveDuration: visible),
                ),
                width: width,
                scale: scale,
              ),
            );
            final card = tester.getRect(find.byType(LiveRoomCard));
            final name = tester.getRect(_field('room-card-anchor-name'));
            final title = tester.getRect(_field('room-card-title'));
            expect(name.left, closeTo(title.left, 0.5));
            expect(name.right, closeTo(title.right, 0.5));
            expect(card.contains(name.topLeft), isTrue);
            expect(name.bottom, lessThanOrEqualTo(card.bottom));
            if (visible) {
              final duration = tester.getRect(_field('room-card-duration'));
              expect(duration.width, greaterThan(0));
              expect(duration.overlaps(name), isFalse);
              expect(duration.bottom, lessThanOrEqualTo(card.bottom));
              if (layout == RoomCardLayout.cover) {
                final audience = tester.getRect(_field('cover-audience-metric'));
                expect(duration.overlaps(audience), isFalse);
                expect(name.width, greaterThanOrEqualTo(card.width - 64));
              } else {
                expect(duration.top, greaterThanOrEqualTo(name.bottom));
              }
            } else {
              expect(_field('room-card-duration'), findsNothing);
            }
            expect(tester.takeException(), isNull, reason: '$width/$scale/$layout/$visible');
          }
        }
      }
    });

    testWidgets('restricted cover prioritizes its badge; compact keeps its separate duration line', (tester) async {
      const restricted = RoomCardData(
        platformId: 'douyu',
        title: '受限房间标题',
        anchorName: '需要保留完整剩余宽度的主播名称',
        durationLabel: '已播 12 小时 59 分',
        isLive: true,
        restrictionLabel: '付费观看',
        audience: RoomAudience(kind: RoomAudienceKind.popularity, value: '987.6万'),
      );
      for (final (layout, width, scale) in [(RoomCardLayout.cover, 188.0, 2.0), (RoomCardLayout.compact, 480.0, 1.5)]) {
        await tester.pumpWidget(
          _scaledCard(
            LiveRoomCard(
              data: restricted,
              appearance: RoomCardAppearance.standard.copyWith(layout: layout, showLiveDuration: true),
            ),
            width: width,
            scale: scale,
          ),
        );
        final card = tester.getRect(find.byType(LiveRoomCard));
        final badge = tester.getRect(_field('room-card-restriction'));
        final audience = tester.getRect(_field('cover-audience-metric'));
        expect(badge.overlaps(audience), isFalse);
        expect(badge.left, greaterThanOrEqualTo(card.left));
        expect(audience.right, lessThanOrEqualTo(card.right));
        expect(badge.bottom, lessThanOrEqualTo(card.bottom));
        expect(audience.bottom, lessThanOrEqualTo(card.bottom));
        // Duration now lives in the caption metadata line and stays visible in both layouts.
        expect(_field('room-card-duration'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    for (final target in [RoomCardTextScrollTarget.anchorName, RoomCardTextScrollTarget.duration]) {
      testWidgets('$target preserves name tap, long press and secondary-click behavior', (tester) async {
        final calls = <String>[];
        await tester.pumpWidget(
          _scaledCard(
            LiveRoomCard(
              data: timed,
              appearance: RoomCardAppearance.standard.copyWith(textScrollTarget: target, showLiveDuration: true),
              onTap: () => calls.add('tap'),
              onLongPress: () => calls.add('menu'),
            ),
          ),
        );
        await _advanceMarquee(tester);
        await tester.tap(_field('room-card-anchor-name'));
        await tester.pump();
        await tester.longPress(_field('room-card-anchor-name'));
        await tester.pump();
        await tester.tap(_field('room-card-anchor-name'), buttons: kSecondaryButton);
        await tester.pump();
        expect(calls, ['tap', 'menu', 'menu']);
        expect(tester.takeException(), isNull);
      });
    }
  });
  group('LiveRoomCard (docs/A-界面设计/A09-浏览界面/A09.1-房间卡片)', () {
    testWidgets('c1, c6: cover, avatar, one-line title, streamer; the audience bottom right in 12-point figures', (
      tester,
    ) async {
      await tester.pumpWidget(_host(const LiveRoomCard(data: _live)));
      final card = tester.getRect(find.byType(LiveRoomCard));
      final cover = tester.getRect(find.byType(AspectRatio).first);
      expect(cover.width / cover.height, closeTo(16 / 9, 0.01));
      // The caption is 64 under the cover (U.4a; 3.x's dense ListTile).
      expect(card.height - cover.height, 64);
      final title = _label(tester, 'room-card-title');
      expect(title.maxLines, 1);
      expect(find.text('Streamer'), findsOneWidget);
      expect(find.text('S'), findsOneWidget); // letter avatar
      final audience = tester.getRect(find.byKey(const ValueKey('cover-audience-metric')));
      expect(audience.right, closeTo(cover.right - 8, 0.5));
      expect(audience.bottom, closeTo(cover.bottom - 8, 0.5));
      final figure = tester.widget<Text>(find.text('84.7万'));
      expect(figure.style?.fontSize, 12);
      expect(figure.style?.fontFeatures, contains(const FontFeature.tabularFigures()));
      expect(find.byIcon(AppIcons.audienceHeat), findsOneWidget);
      // Single-platform lists do not mark the platform ("automatic").
      expect(find.byKey(const ValueKey('room-card-platform-badge')), findsNothing);
    });

    testWidgets('c2: the platform as logo and name on the top left: automatic in mixed lists, always, hidden', (
      tester,
    ) async {
      await tester.pumpWidget(_host(const LiveRoomCard(data: _live, mixedPlatforms: true)));
      final badge = find.byKey(const ValueKey('room-card-platform-badge'));
      expect(badge, findsOneWidget);
      expect(find.descendant(of: badge, matching: find.text('斗鱼')), findsOneWidget);
      expect(find.descendant(of: badge, matching: find.byType(PlatformLogo)), findsOneWidget);
      final cover = tester.getRect(find.byType(AspectRatio).first);
      expect(tester.getTopLeft(badge), cover.topLeft + const Offset(8, 8));

      await tester.pumpWidget(_host(const LiveRoomCard(data: _live, appearance: RoomCardAppearance.detailed)));
      expect(badge, findsOneWidget);
      final hidden = RoomCardAppearance.standard.withPlatformBadgeMode(RoomCardPlatformBadgeMode.hidden);
      await tester.pumpWidget(_host(LiveRoomCard(data: _live, appearance: hidden, mixedPlatforms: true)));
      expect(badge, findsNothing);
      expect(LiveRoomCard.showsPlatform(RoomCardAppearance.standard, mixedPlatforms: false), isFalse);
    });

    testWidgets('c3, c4, c7: replay uses distinct REC #C81E32 vs LIVE #EF4444; offline dimmed and marked', (
      tester,
    ) async {
      const replay = RoomCardData(platformId: 'huya', title: 't', anchorName: 'n', isReplay: true);
      await tester.pumpWidget(_host(const LiveRoomCard(data: replay)));
      final chip = tester.widget<CoverChip>(find.byKey(const ValueKey('room-card-replay-badge')));
      final tokens = LiveColorTokens.of(tester.element(find.byType(LiveRoomCard)));
      expect(chip.background, tokens.rec);
      expect(tokens.rec, isNot(tokens.live));
      expect(find.text('录播'), findsOneWidget);

      const offline = RoomCardData(
        platformId: 'huya',
        title: 't',
        anchorName: 'n',
        isOffline: true,
        restrictionLabel: '付费',
      );
      await tester.pumpWidget(_host(const LiveRoomCard(data: offline)));
      expect(find.byKey(const ValueKey('room-card-offline-dim')), findsOneWidget);
      expect(find.text('未开播'), findsOneWidget);
      final cover = tester.getRect(find.byType(AspectRatio).first);
      final restriction = tester.getRect(find.byKey(const ValueKey('room-card-restriction')));
      final offlineBadge = tester.getRect(find.byKey(const ValueKey('room-card-offline')));
      expect(restriction.overlaps(offlineBadge), isFalse);
      expect(cover.contains(restriction.center), isTrue);
      expect(find.text('付费'), findsOneWidget);
      expect(find.byKey(const ValueKey('cover-audience-metric')), findsNothing);
    });

    testWidgets('c1, c5: checking replaces the status; a missing cover shows the TV placeholder, not "offline"', (
      tester,
    ) async {
      await tester.pumpWidget(_host(const LiveRoomCard(data: _live, statusPending: true, statusPendingLabel: '状态待确认')));
      expect(find.text('状态待确认'), findsOneWidget);
      expect(find.byIcon(AppIcons.statusPending), findsOneWidget);
      expect(find.byKey(const ValueKey('cover-audience-metric')), findsNothing);
      expect(find.byKey(const ValueKey('room-card-cover-placeholder')), findsOneWidget);
      expect(find.byIcon(AppIcons.coverPlaceholder), findsOneWidget);
      expect(find.byIcon(AppIcons.networkError), findsNothing);
    });

    testWidgets('c3: L1 surface + 1 px hairline across Light Paper, Dark Theater, and OLED; 12 px default radius', (
      tester,
    ) async {
      var deleted = 0;
      await tester.pumpWidget(_host(LiveRoomCard(data: _live, showDelete: true, onDelete: () => deleted++)));
      Material surface() => tester.widget<Material>(find.byKey(const ValueKey('room-card-surface')));
      RoundedRectangleBorder shape() => surface().shape! as RoundedRectangleBorder;
      expect(surface().color, LiveColorTokens.lightPaper.surface);
      expect(shape().borderRadius, AppRadii.md);
      expect(shape().side.width, 1);
      expect(shape().side.color, LiveColorTokens.lightPaper.borderSubtle);
      await tester.tap(find.byKey(const ValueKey('room-card-delete')));
      expect(deleted, 1);

      await tester.pumpWidget(
        _host(
          const LiveRoomCard(data: _live),
          theme: const LiveTheme(primaryColor: Colors.blue).dark,
        ),
      );
      await tester.pumpAndSettle();
      expect(surface().color, LiveColorTokens.darkTheater.surface);
      expect(shape().side.color, LiveColorTokens.darkTheater.borderSubtle);
      final title = _label(tester, 'room-card-title');
      expect(title.style?.color, LiveColorTokens.darkTheater.ink);

      await tester.pumpWidget(
        _host(
          const LiveRoomCard(data: _live),
          theme: const LiveTheme(primaryColor: Colors.blue, pureBlack: true).dark,
        ),
      );
      await tester.pumpAndSettle();
      expect(surface().color, LiveColorTokens.oledBlack.surface);
      expect(shape().side.color, LiveColorTokens.oledBlack.borderSubtle);
    });

    testWidgets('A04.1: the cover chips grow at most 1.3× with the text size and stay inside their capsule', (
      tester,
    ) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: _host(const LiveRoomCard(data: _live)),
        ),
      );
      final text = find.descendant(of: find.byType(CoverChip), matching: find.text('84.7万'));
      expect(MediaQuery.textScalerOf(tester.element(text)).scale(10) / 10, closeTo(1.3, 0.001));
      // A line of the chip's words at that size fits the 22-high capsule.
      final style = tester.widget<Text>(text).style!;
      expect(style.fontSize! * style.height! * 1.3, lessThanOrEqualTo(22));
    });

    testWidgets('appendix A 14: tap opens, long press and right click open the dialog', (tester) async {
      final calls = <String>[];
      await tester.pumpWidget(
        _host(LiveRoomCard(data: _live, onTap: () => calls.add('tap'), onLongPress: () => calls.add('menu'))),
      );
      await tester.tap(find.byType(LiveRoomCard));
      await tester.pumpAndSettle();
      await tester.longPress(find.byType(LiveRoomCard));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(LiveRoomCard), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(calls, ['tap', 'menu', 'menu']);
    });

    testWidgets('c9: a mouse tints the card and shows the whole title; keyboard focus draws FocusRing', (tester) async {
      FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
      addTearDown(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);
      var opened = 0;
      await tester.pumpWidget(_host(LiveRoomCard(data: _live, onTap: () => opened++)));
      final tokens = LiveColorTokens.of(tester.element(find.byType(LiveRoomCard)));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(500, 500));
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.byType(LiveRoomCard)));
      await tester.pump();
      expect(tester.widget<Material>(find.byKey(const ValueKey('room-card-surface'))).color, tokens.surface2);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.byTooltip(_live.title), findsOneWidget); // the whole title on hover
      await mouse.moveTo(const Offset(500, 500));
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final ringPaint = tester.widget<CustomPaint>(
        find.descendant(of: find.byKey(const ValueKey('room-card-ring')), matching: find.byType(CustomPaint)).first,
      );
      final painter = ringPaint.foregroundPainter! as FocusRingPainter;
      expect(painter.color, tokens.focus);
      expect(painter.width, 2);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(opened, 1);
    });

    testWidgets('RTL mirrors cover overlay slots via PositionedDirectional', (tester) async {
      await tester.pumpWidget(
        _host(
          const Directionality(
            textDirection: TextDirection.rtl,
            child: LiveRoomCard(data: _live, mixedPlatforms: true),
          ),
        ),
      );
      final cover = tester.getRect(find.byType(AspectRatio).first);
      final platform = tester.getRect(find.byKey(const ValueKey('room-card-platform-badge')));
      final audience = tester.getRect(find.byKey(const ValueKey('cover-audience-metric')));
      expect(platform.right, closeTo(cover.right - 8, 0.5), reason: 'top-start sits on the right in RTL');
      expect(audience.left, closeTo(cover.left + 8, 0.5), reason: 'bottom-end sits on the left in RTL');
    });

    testWidgets('V02.12 (issue #10): a followed room has a heart after the platform badge, its words "已关注"', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final heart = find.byKey(const ValueKey('room-card-followed'));
      await tester.pumpWidget(_host(LiveRoomCard(data: _live, followed: true, onTap: () {})));
      // A screen reader says it with the card: the card's node keeps only its
      // own tooltip (the title), so the heart's words are a label.
      expect(tester.getSemantics(find.byType(InkWell).first).label, contains('已关注'));
      final cover = tester.getRect(find.byType(AspectRatio).first);
      // A single-platform list has no badge: the heart is in its place.
      expect(tester.getRect(heart), Rect.fromLTWH(cover.left + 8, cover.top + 8, 22, 22));
      expect(find.byWidgetPredicate((widget) => widget is Tooltip && widget.message == '已关注'), findsOneWidget);
      final icon = tester.widget<Icon>(find.descendant(of: heart, matching: find.byType(Icon)));
      expect(icon.icon, AppIcons.followedHeart);
      expect(icon.color, LiveRoomCardColors.followed);
      // A mixed list: after the badge.
      await tester.pumpWidget(_host(const LiveRoomCard(data: _live, followed: true, mixedPlatforms: true)));
      final badge = tester.getRect(find.byKey(const ValueKey('room-card-platform-badge')));
      expect(tester.getTopLeft(heart), Offset(badge.right + 4, badge.top));
      // The compact row: with the figures when wide, alone when narrow.
      const compact = LiveRoomCard(data: _live, followed: true, appearance: RoomCardAppearance.compact);
      await tester.pumpWidget(_host(compact, width: 393));
      expect(heart, findsOneWidget);
      expect(find.text('84.7万'), findsOneWidget);
      await tester.pumpWidget(_host(compact));
      expect(heart, findsOneWidget);
      expect(find.text('84.7万'), findsNothing);
      await tester.pumpWidget(_host(const LiveRoomCard(data: _live)));
      expect(heart, findsNothing);
      semantics.dispose();
    });

    testWidgets('the compact row of the "简洁" preset (3.x), with the platform badge in mixed lists', (tester) async {
      await tester.pumpWidget(
        _host(const LiveRoomCard(data: _live, appearance: RoomCardAppearance.compact), width: 393),
      );
      expect(find.byKey(const ValueKey('room-card-compact-layout')), findsOneWidget);
      expect(find.text('84.7万'), findsOneWidget);
      await tester.pumpWidget(_host(const LiveRoomCard(data: _live, appearance: RoomCardAppearance.compact)));
      // Narrow: no figures beside the title (3.x: from 260).
      expect(find.text('84.7万'), findsNothing);
    });

    testWidgets('A09.11: the introduction line takes the second line; the size, the avatar and RoomRow keep the name', (
      tester,
    ) async {
      const channel = RoomCardData(
        platformId: 'picarto',
        title: 'Streamer',
        anchorName: 'Streamer',
        introLine: 'Home of the art stream',
      );
      await tester.pumpWidget(_host(const LiveRoomCard(data: _live)));
      final size = tester.getSize(find.byType(LiveRoomCard));
      for (final appearance in [RoomCardAppearance.standard, RoomCardAppearance.compact]) {
        await tester.pumpWidget(_host(LiveRoomCard(data: channel, appearance: appearance)));
        final line = _label(tester, 'room-card-anchor-name');
        expect(line.data, 'Home of the art stream', reason: appearance.toString());
        expect(line.maxLines, 1);
        expect(find.text('S'), findsOneWidget, reason: "the avatar's letter is the streamer's");
      }
      await tester.pumpWidget(_host(const LiveRoomCard(data: channel)));
      expect(tester.getSize(find.byType(LiveRoomCard)), size);
      await tester.pumpWidget(_host(const RoomRow(data: channel), width: 393));
      expect(find.text('Home of the art stream'), findsNothing);
      expect(find.text('Streamer'), findsNWidgets(2));
      const plain = RoomCardData(platformId: 'picarto', title: 'Streamer', anchorName: 'Streamer');
      expect(channel == plain, isFalse);
      expect(channel.hashCode == plain.hashCode, isFalse);
    });

    testWidgets('c8: the skeleton is the size of the card and has no animation', (tester) async {
      await tester.pumpWidget(_host(const RoomCardSkeleton()));
      final skeleton = tester.getSize(find.byKey(const ValueKey('room-card-skeleton')));
      await tester.pumpWidget(_host(const LiveRoomCard(data: _live)));
      final card = tester.getSize(find.byType(LiveRoomCard));
      expect(skeleton, card);
      await tester.pumpWidget(_host(const RoomCardSkeleton()));
      expect(tester.hasRunningAnimations, isFalse);
      expect(LiveRoomCardMetrics.extent(itemWidth: 188, dense: true), closeTo(188 * 9 / 16 + 64, 0.01));
      expect(LiveRoomCardMetrics.captionHeight(dense: false), 72);
    });
  });

  group('RoomRow (U.4c c5)', () {
    testWidgets('the avatar with the platform logo, the streamer and the last title; 64 high', (tester) async {
      final calls = <String>[];
      await tester.pumpWidget(
        _host(RoomRow(data: _live, onTap: () => calls.add('tap'), onLongPress: () => calls.add('menu')), width: 393),
      );
      expect(tester.getSize(find.byType(RoomRow)).height, 64);
      expect(find.byKey(const ValueKey('room-row-platform')), findsOneWidget);
      final name = tester.getTopLeft(find.text('Streamer'));
      final title = tester.getTopLeft(find.text(_live.title));
      expect(name.dy, lessThan(title.dy));
      await tester.tap(find.byType(RoomRow));
      await tester.longPress(find.byType(RoomRow));
      await tester.tap(find.byType(RoomRow), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(calls, ['tap', 'menu', 'menu']);
    });
  });

  group('FollowPill (U.2a change 12, U.4a c11)', () {
    testWidgets('"＋ 关注" in the primary colour, "✓ 已关注" grey; null greys it out', (tester) async {
      var pressed = 0;
      Widget pill({required bool followed, bool enabled = true}) => _host(
        FollowPill(
          followed: followed,
          followLabel: '关注',
          followedLabel: '已关注',
          onPressed: enabled ? () => pressed++ : null,
        ),
      );
      await tester.pumpWidget(pill(followed: false));
      expect(find.text('关注'), findsOneWidget);
      expect(find.byIcon(AppIcons.follow), findsOneWidget);
      await tester.tap(find.byType(FollowPill));
      expect(pressed, 1);
      await tester.pumpWidget(pill(followed: true));
      expect(find.text('已关注'), findsOneWidget);
      expect(find.byIcon(AppIcons.followed), findsOneWidget);
      await tester.pumpWidget(pill(followed: true, enabled: false));
      await tester.tap(find.byType(FollowPill));
      expect(pressed, 1);
    });
  });

  group('GridColumns (UI_PLAN §5.3, U.4a c15)', () {
    test('room cards: the table of U.4a (the side rail takes 81 from 600 up)', () {
      int columns(double window) => GridColumns.rooms(width: window >= 600 ? window - 81 : window, windowWidth: window);
      expect([360.0, 393.0, 600.0, 740.0, 852.0, 1024.0, 1280.0, 1440.0, 1920.0, 2560.0].map(columns), [
        2, 2, 2, 3, 4, 5, 5, 6, 8, 8, //
      ]);
      // A page without the rail (area rooms, U.4e).
      int page(double window) => GridColumns.rooms(width: window, windowWidth: window);
      expect([393.0, 600.0, 852.0, 1024.0, 1280.0, 1440.0, 1920.0].map(page), [2, 3, 4, 5, 6, 6, 8]);
      expect(GridColumns.itemWidth(width: 393, columns: 2), closeTo(187.5, 0.01));
    });

    test('area cards: 3–10 columns with 110 / 130 / 150 (U.4d c5, U.4f c6)', () {
      int columns(double window) => GridColumns.areas(width: window >= 600 ? window - 81 : window, windowWidth: window);
      expect([360.0, 393.0, 680.0, 700.0, 852.0, 1024.0, 1280.0, 1440.0, 1920.0].map(columns), [
        3, 3, 4, 4, 5, 6, 7, 8, 10, //
      ]);
      expect(GridColumns.areas(width: 1280, windowWidth: 1280), 8);
      expect(WindowWidthClass.of(599), WindowWidthClass.compact);
      expect(WindowWidthClass.of(840), WindowWidthClass.expanded);
      expect(WindowWidthClass.of(1600), WindowWidthClass.extraLarge);
    });
  });

  group('showAdaptivePanel', () {
    testWidgets('the same content from the bottom, or on the right 360 wide; ✕ closes it', (tester) async {
      Future<void> open(Size size, {required bool side}) async {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () => showAdaptivePanel<void>(
                  context,
                  side: side,
                  builder: (_) => const PanelHeader(title: '全部平台', closeTooltip: '关闭'),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
      }

      addTearDown(tester.view.reset);
      await open(const Size(393, 852), side: false);
      expect(find.byType(BottomSheet), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('panel-close')));
      await tester.pumpAndSettle();
      expect(find.text('全部平台'), findsNothing);

      await open(const Size(1280, 800), side: true);
      final panel = tester.getRect(find.byKey(const ValueKey('side-panel')));
      expect(panel.width, sidePanelWidth);
      expect(panel.right, 1280);
      expect(panel.height, 800);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('全部平台'), findsNothing);
    });
  });
}
