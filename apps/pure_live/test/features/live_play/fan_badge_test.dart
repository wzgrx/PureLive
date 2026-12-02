import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/danmaku/chat_feed.dart';
import 'package:pure_live/features/live_play/danmaku/chat_list.dart';
import 'package:pure_live/features/live_play/danmaku/fan_badge.dart';
import 'package:pure_live/features/live_play/local_interaction/local_chat_line.dart';
import 'package:pure_live/shared/danmaku/chat_list_settings.dart';

import '../../support.dart';

const ValueKey<String> _chipKey = ValueKey('live-play-chat-fans');
const _bands = <(int, Color)>[
  (1, Color(0xFF0E7C6B)),
  (6, Color(0xFF126FA8)),
  (11, Color(0xFF2A4FB8)),
  (16, Color(0xFF5B36B8)),
  (21, Color(0xFF8E2FA8)),
  (26, Color(0xFFB02A5E)),
  (31, Color(0xFFB83232)),
  (36, Color(0xFF9A5A00)),
  (41, Color(0xFFE8B93E)),
];
final Map<String, ThemeData> _themes = {
  'light': const LiveTheme().light,
  'dark': const LiveTheme().dark,
  'pure black': const LiveTheme(pureBlack: true).dark,
};

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  required ThemeData theme,
  double width = 360,
  double textScale = 1,
}) async {
  await tester.pumpWidget(
    LiveUiScope(
      config: const LiveUiConfig(),
      child: MaterialApp(
        theme: theme,
        themeAnimationDuration: Duration.zero,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: width, child: child),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

ChatChip _chip(WidgetTester tester) {
  final view = find.byType(FanBadgeView);
  expect(view, findsOneWidget);
  final chip = find.descendant(of: view, matching: find.byType(ChatChip));
  expect(chip, findsOneWidget, reason: 'the shared view must still render the real ChatChip');
  expect(find.byKey(_chipKey), findsOneWidget, reason: 'only the chip owns the legacy key');
  final widget = tester.widget<ChatChip>(chip);
  expect(widget.key, _chipKey);
  return widget;
}

ChatLine _line({LiveFanBadgeColors? colors, String name = '跨平台粉丝团', String level = '22'}) => ChatLine.chat(
  LiveMessage(
    type: LiveMessageType.chat,
    userName: '保留发送者完整昵称用于换行',
    message: '完整消息不会被徽章替代，窄栏中仍需正常换行。',
    color: LiveMessageColor.white,
    fansName: name,
    fansLevel: level,
    fansColors: colors,
  ),
);

void main() {
  setUpAll(loadStrings);

  testWidgets('all nine shared bands have readable rendered fills in light, dark and pure black', (tester) async {
    for (final MapEntry(key: themeName, value: theme) in _themes.entries) {
      final ends = <Color>{};
      for (final (level, lightBand) in _bands) {
        await _pump(
          tester,
          FanBadgeView(theme: theme, name: '共享牌', level: '$level', chipKey: _chipKey),
          theme: theme,
        );
        final chip = _chip(tester);
        final gradient = chip.gradient! as LinearGradient;
        final stops = gradient.colors;
        final reason = '$themeName, level $level';
        expect(stops, hasLength(2), reason: reason);
        expect(chip.border, isNull, reason: '$reason: only native medals supply an outline');
        expect(chip.text, '共享牌 $level', reason: reason);
        expect(chip.style!.fontSize, greaterThanOrEqualTo(12), reason: reason);
        expect(chip.style!.fontWeight, FontWeight.w600, reason: reason);
        ends.add(stops.last);
        if (themeName == 'light') expect(stops.last, lightBand, reason: '$reason: the design palette');
        for (var step = 0; step <= 16; step++) {
          final fill = Color.lerp(stops.first, stops.last, step / 16)!;
          expect(
            contrastRatio(chip.style!.color!, fill),
            greaterThanOrEqualTo(chatNameContrast),
            reason: '$reason: actual gradient fill at $step/16',
          );
        }
        expect(tester.takeException(), isNull, reason: reason);
      }
      expect(ends, hasLength(9), reason: '$themeName: distinct ranks must not collapse to a single safe colour');
    }
  });

  testWidgets('no level keeps the blue fallback, trimmed label and a single chip key', (tester) async {
    final theme = _themes['light']!;
    await _pump(
      tester,
      FanBadgeView(theme: theme, name: '  普通牌  ', chipKey: _chipKey),
      theme: theme,
    );
    final chip = _chip(tester);
    expect(chip.text, '普通牌');
    expect((chip.gradient! as LinearGradient).colors, [
      FanBadgeView.defaultGradientStart,
      FanBadgeView.defaultGradientEnd,
    ]);
    expect(chip.border, isNull);
    expect(tester.widget<FanBadgeView>(find.byType(FanBadgeView)).key, isNull);
    await _pump(
      tester,
      FanBadgeView(theme: theme, name: '  ', level: '41', chipKey: _chipKey),
      theme: theme,
    );
    expect(find.byType(ChatChip), findsNothing, reason: 'an absent medal name must not leave a floating rank');
  });

  testWidgets('Bilibili, Douyu and Huya preserve native RGB and outline ahead of fallback styling', (tester) async {
    const native = LiveFanBadgeColors(
      start: LiveMessageColor(30, 80, 160),
      end: LiveMessageColor(50, 105, 190),
      border: LiveMessageColor(255, 220, 20),
    );
    for (final site in [SiteIds.bilibili, SiteIds.douyu, SiteIds.huya]) {
      for (final theme in [_themes['light']!, _themes['pure black']!]) {
        await _pump(
          tester,
          ChatLineView(
            line: _line(colors: native, name: '原生牌'),
            platform: site,
          ),
          theme: theme,
        );
        final chip = _chip(tester);
        expect(chip.background, const Color(0xFF1E50A0), reason: site);
        expect((chip.gradient! as LinearGradient).colors, [
          const Color(0xFF1E50A0),
          const Color(0xFF3269BE),
        ], reason: site);
        expect((chip.border! as Border).top.color, const Color(0xFFFFDC14), reason: site);
        expect(chip.text, '原生牌 22', reason: site);
      }
    }
  });

  testWidgets('Douyu and Huya keep their tinted blocks readable on the actual list surface', (tester) async {
    for (final site in [SiteIds.douyu, SiteIds.huya]) {
      for (final (theme, style) in [
        (_themes['light']!, ChatListStyle.card),
        (_themes['pure black']!, ChatListStyle.compact),
      ]) {
        await _pump(
          tester,
          ChatLineView(line: _line(), platform: site, style: style),
          theme: theme,
        );
        final chip = _chip(tester);
        final ground = style == ChatListStyle.card
            ? theme.colorScheme.surfaceContainerLowest
            : theme.colorScheme.surface;
        expect(chip.gradient, isNull, reason: '$site: native tinted style must not become a generic gradient');
        expect(chip.border, isNull, reason: '$site: fallback styling must not invent a native outline');
        expect(chip.background.a, closeTo(0.16, 0.0001));
        expect(
          contrastRatio(chip.style!.color!, Color.alphaBlend(chip.background, ground)),
          greaterThanOrEqualTo(chatNameContrast),
          reason: '$site, $style: ink against the composited tint, not against an unrelated solid colour',
        );
      }
    }
  });

  testWidgets('native solid medals and extreme gradients keep source colours without a universal contrast claim', (
    tester,
  ) async {
    final theme = _themes['dark']!;
    const gold = LiveFanBadgeColors(start: LiveMessageColor(232, 185, 62));
    await _pump(
      tester,
      FanBadgeView(
        theme: theme,
        name: '原生金牌',
        level: '41',
        nativeColors: gold,
        color: const Color(0xFFFF0000),
        look: FanBadgeLook.tinted,
        chipKey: _chipKey,
      ),
      theme: theme,
    );
    final solid = _chip(tester);
    expect(solid.background, const Color(0xFFE8B93E));
    expect(solid.gradient, isNull);
    expect(solid.style!.shadows, isNull, reason: 'readable native medals keep their normal text');
    expect(contrastRatio(solid.style!.color!, solid.background), greaterThanOrEqualTo(chatNameContrast));

    const extreme = LiveFanBadgeColors(
      start: LiveMessageColor(0, 0, 0),
      end: LiveMessageColor.white,
      border: LiveMessageColor(18, 111, 168),
    );
    await _pump(
      tester,
      FanBadgeView(theme: theme, name: '原生极端牌', nativeColors: extreme, chipKey: _chipKey),
      theme: theme,
    );
    final chip = _chip(tester);
    expect((chip.gradient! as LinearGradient).colors, [const Color(0xFF000000), const Color(0xFFFFFFFF)]);
    expect((chip.border! as Border).top.color, const Color(0xFF126FA8));
    expect(chip.style!.color, isNotNull);
    expect(chip.style!.shadows, isNotEmpty, reason: 'an extreme native fill needs a visible glyph edge');
    expect(chip.style!.shadows!.map((shadow) => shadow.color).toSet(), {const Color(0xFF000000)});
    // A source-authored black-to-white fill cannot guarantee 4.5:1 everywhere.
    // Preserve its actual RGB; do not replace it with the generic palette to pass a test.
    expect(tester.takeException(), isNull);
  });

  testWidgets('shared medals stay inside narrow and wide chat lines with enlarged text in both list styles', (
    tester,
  ) async {
    for (final (width, scale, theme) in [
      (280.0, 1.3, _themes['light']!),
      (280.0, 2.0, _themes['dark']!),
      (720.0, 2.0, _themes['pure black']!),
    ]) {
      for (final style in ChatListStyle.values) {
        await _pump(
          tester,
          ChatLineView(
            line: _line(level: '41'),
            style: style,
          ),
          theme: theme,
          width: width,
          textScale: scale,
        );
        _chip(tester);
        final line = tester.getRect(find.byType(ChatLineView));
        final badge = tester.getRect(find.byKey(_chipKey));
        final reason = '$width, $scale, $style';
        expect(line.width, width, reason: reason);
        expect(badge.left, greaterThanOrEqualTo(line.left), reason: reason);
        expect(badge.right, lessThanOrEqualTo(line.right), reason: reason);
        expect(badge.top, greaterThanOrEqualTo(line.top), reason: reason);
        expect(badge.bottom, lessThanOrEqualTo(line.bottom), reason: reason);
        expect(find.textContaining('保留发送者完整昵称用于换行', findRichText: true), findsOneWidget);
        expect(find.byType(EmoteText), findsOneWidget);
        expect(tester.takeException(), isNull, reason: reason);
      }
    }
  });
}
