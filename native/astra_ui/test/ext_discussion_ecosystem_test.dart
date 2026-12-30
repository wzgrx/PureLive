import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';
import 'package:purelive_astra_ui/src/studio64/ext_platform_ecosystem.dart';
import 'package:purelive_astra_ui/src/studio64/ext_portrait_discussion.dart';
import 'package:purelive_astra_ui/studio64.dart' show SurfaceSpec64;

SurfaceSpec64 _spec(
  String id, {
  String profile = 'android',
  String stage = 'main',
  double width = 393,
  double height = 852,
  bool dark = true,
  String group = 'discussion64',
}) {
  final key = stage == 'main' ? '$id--$profile' : '$id--$profile--$stage';
  return SurfaceSpec64(
    [key, width, height, dark, 'extension', id, stage, ''],
    {
      'title': id,
      'group': group,
      'modes': {
        'main': {'name': id},
      },
    },
  );
}

Future<({List<String> toasts, List<String> navs, int backs})> _mount(
  WidgetTester tester,
  SurfaceSpec64 spec, {
  required Widget? Function(
    BuildContext context,
    SurfaceSpec64 spec, {
    required VoidCallback onBack,
    required ValueChanged<String> onNavigate,
    required ValueChanged<String> onToast,
  })
  builder,
}) async {
  tester.view.physicalSize = Size(spec.width, spec.height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final toasts = <String>[];
  final navs = <String>[];
  var backs = 0;

  await tester.pumpWidget(
    MaterialApp(
      theme: AstraTheme.build(
        brightness: spec.dark ? Brightness.dark : Brightness.light,
        television: spec.tv,
      ),
      home: MediaQuery(
        data: MediaQueryData(
          size: Size(spec.width, spec.height),
          textScaler: TextScaler.linear(spec.scale),
        ),
        child: InteractionConfig64(
          data: InteractionConfigData64(
            motionProfile: MotionProfile64.spring,
            materiality: MaterialityTier64.liquidGlass,
            television: spec.tv,
          ),
          child: Builder(
            builder: (ctx) =>
                builder(
                  ctx,
                  spec,
                  onBack: () => backs++,
                  onNavigate: navs.add,
                  onToast: toasts.add,
                ) ??
                const SizedBox.shrink(),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (toasts: toasts, navs: navs, backs: backs);
}

void main() {
  testWidgets('Extension builders return null for unknown spec IDs', (
    tester,
  ) async {
    final unknown = _spec('route.Unknown');
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) {
            expect(
              buildExtPortraitDiscussion64(
                ctx,
                unknown,
                onBack: () {},
                onNavigate: (_) {},
                onToast: (_) {},
              ),
              isNull,
            );
            expect(
              buildExtPlatformEcosystem64(
                ctx,
                unknown,
                onBack: () {},
                onNavigate: (_) {},
                onToast: (_) {},
              ),
              isNull,
            );
            return const SizedBox.shrink();
          },
        ),
      ),
    );
  });

  group('Zero overflow across all 8 identities x 6 viewports', () {
    const viewports = [
      (profile: 'narrow', w: 320.0, h: 640.0, dark: false),
      (profile: 'large', w: 393.0, h: 852.0, dark: true),
      (profile: 'fold', w: 712.0, h: 840.0, dark: true),
      (profile: 'ipad', w: 1024.0, h: 768.0, dark: false),
      (profile: 'windows', w: 1280.0, h: 800.0, dark: true),
      (profile: 'tv', w: 1280.0, h: 720.0, dark: true),
    ];

    const discussionIds = [
      'room.zone4_tabs',
      'room.sc_ticker_rail',
      'room.discussion_filters',
      'room.vpn_live_slot',
    ];
    const ecosystemIds = [
      'platforms.badges_ranks',
      'platforms.gifts_combos',
      'platforms.rich_formats',
      'platforms.all35_matrix',
    ];

    for (final vp in viewports) {
      for (final id in discussionIds) {
        testWidgets('$id on ${vp.profile} (${vp.w.round()}x${vp.h.round()})', (
          tester,
        ) async {
          await _mount(
            tester,
            _spec(
              id,
              profile: vp.profile,
              width: vp.w,
              height: vp.h,
              dark: vp.dark,
            ),
            builder: buildExtPortraitDiscussion64,
          );
          expect(tester.takeException(), isNull);
        });
      }
      for (final id in ecosystemIds) {
        testWidgets('$id on ${vp.profile} (${vp.w.round()}x${vp.h.round()})', (
          tester,
        ) async {
          await _mount(
            tester,
            _spec(
              id,
              profile: vp.profile,
              width: vp.w,
              height: vp.h,
              dark: vp.dark,
              group: 'ecosystem35',
            ),
            builder: buildExtPlatformEcosystem64,
          );
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('All 16 non-default stages render distinct initial widget state', () {
    testWidgets('room.zone4_tabs: main vs highlights vs compact', (
      tester,
    ) async {
      await _mount(
        tester,
        _spec('room.zone4_tabs', stage: 'main'),
        builder: buildExtPortraitDiscussion64,
      );
      expect(find.text('Zone 4/5/6'), findsOneWidget);
      expect(find.text('醒目留言精选置顶'), findsNothing);

      await _mount(
        tester,
        _spec('room.zone4_tabs', stage: 'highlights'),
        builder: buildExtPortraitDiscussion64,
      );
      expect(find.text('醒目精选'), findsOneWidget);
      expect(find.text('醒目留言精选置顶'), findsOneWidget);

      await _mount(
        tester,
        _spec('room.zone4_tabs', stage: 'compact'),
        builder: buildExtPortraitDiscussion64,
      );
      expect(find.text('紧凑 320dp'), findsOneWidget);
      expect(find.text('Zone 4 紧凑栏'), findsOneWidget);
    });

    testWidgets('room.sc_ticker_rail: main vs expanded vs multicurrency', (
      tester,
    ) async {
      await _mount(
        tester,
        _spec('room.sc_ticker_rail', stage: 'main'),
        builder: buildExtPortraitDiscussion64,
      );
      expect(find.byKey(const ValueKey('sc-expanded-detail')), findsNothing);

      await _mount(
        tester,
        _spec('room.sc_ticker_rail', stage: 'expanded'),
        builder: buildExtPortraitDiscussion64,
      );
      expect(find.byKey(const ValueKey('sc-expanded-detail')), findsOneWidget);
      expect(find.text('已展开 ¥2,000'), findsOneWidget);

      await _mount(
        tester,
        _spec('room.sc_ticker_rail', stage: 'multicurrency'),
        builder: buildExtPortraitDiscussion64,
      );
      expect(find.text('全球多币种'), findsOneWidget);
      expect(find.text('\$100 USD'), findsOneWidget);
    });

    testWidgets('room.discussion_filters: main vs marked vs blocks', (
      tester,
    ) async {
      await _mount(
        tester,
        _spec('room.discussion_filters', stage: 'main'),
        builder: buildExtPortraitDiscussion64,
      );
      expect(find.byKey(const ValueKey('filters-marked-banner')), findsNothing);
      expect(find.byKey(const ValueKey('filters-blocks-tray')), findsNothing);

      await _mount(
        tester,
        _spec('room.discussion_filters', stage: 'marked'),
        builder: buildExtPortraitDiscussion64,
      );
      expect(
        find.byKey(const ValueKey('filters-marked-banner')),
        findsOneWidget,
      );

      await _mount(
        tester,
        _spec('room.discussion_filters', stage: 'blocks'),
        builder: buildExtPortraitDiscussion64,
      );
      expect(find.byKey(const ValueKey('filters-blocks-tray')), findsOneWidget);
    });

    testWidgets('room.vpn_live_slot: main vs tray vs direct', (tester) async {
      await _mount(
        tester,
        _spec('room.vpn_live_slot', stage: 'main'),
        builder: buildExtPortraitDiscussion64,
      );
      expect(find.byKey(const ValueKey('vpn-slot-tray')), findsNothing);
      expect(find.text('Twitch · KaelLive'), findsOneWidget);

      await _mount(
        tester,
        _spec('room.vpn_live_slot', stage: 'tray'),
        builder: buildExtPortraitDiscussion64,
      );
      expect(find.byKey(const ValueKey('vpn-slot-tray')), findsOneWidget);

      await _mount(
        tester,
        _spec('room.vpn_live_slot', stage: 'direct'),
        builder: buildExtPortraitDiscussion64,
      );
      expect(find.text('国内直连 · 0 代理开销'), findsOneWidget);
      // Toggling transport to direct preserves the active room identity.
      expect(find.text('Twitch · KaelLive'), findsOneWidget);
      expect(find.textContaining('仅换传输线路不切房'), findsOneWidget);
    });

    testWidgets('platforms.badges_ranks: main vs western vs krjp', (
      tester,
    ) async {
      await _mount(
        tester,
        _spec('platforms.badges_ranks', stage: 'main', group: 'ecosystem35'),
        builder: buildExtPlatformEcosystem64,
      );
      expect(find.text('哔哩哔哩'), findsOneWidget);

      await _mount(
        tester,
        _spec('platforms.badges_ranks', stage: 'western', group: 'ecosystem35'),
        builder: buildExtPlatformEcosystem64,
      );
      expect(find.byKey(const ValueKey('badges-7tv-baseline')), findsOneWidget);

      await _mount(
        tester,
        _spec('platforms.badges_ranks', stage: 'krjp', group: 'ecosystem35'),
        builder: buildExtPlatformEcosystem64,
      );
      expect(find.text('SOOP'), findsOneWidget);
      expect(find.text('CHZZK'), findsOneWidget);
    });

    testWidgets('platforms.gifts_combos: main vs burst vs unmerged', (
      tester,
    ) async {
      await _mount(
        tester,
        _spec('platforms.gifts_combos', stage: 'main', group: 'ecosystem35'),
        builder: buildExtPlatformEcosystem64,
      );
      expect(find.text('连击 ×66'), findsOneWidget);

      await _mount(
        tester,
        _spec('platforms.gifts_combos', stage: 'burst', group: 'ecosystem35'),
        builder: buildExtPlatformEcosystem64,
      );
      expect(find.text('爆发 ×520'), findsOneWidget);

      await _mount(
        tester,
        _spec(
          'platforms.gifts_combos',
          stage: 'unmerged',
          group: 'ecosystem35',
        ),
        builder: buildExtPlatformEcosystem64,
      );
      expect(find.text('未合并流'), findsOneWidget);
      expect(find.textContaining('未合并独立行'), findsWidgets);
    });

    testWidgets('platforms.rich_formats: main vs bidi vs overflow', (
      tester,
    ) async {
      await _mount(
        tester,
        _spec('platforms.rich_formats', stage: 'main', group: 'ecosystem35'),
        builder: buildExtPlatformEcosystem64,
      );
      expect(find.text('指令与富文本'), findsWidgets);

      await _mount(
        tester,
        _spec('platforms.rich_formats', stage: 'bidi', group: 'ecosystem35'),
        builder: buildExtPlatformEcosystem64,
      );
      expect(find.byKey(const ValueKey('rich-bidi-rtl-box')), findsOneWidget);
      final bidiY = tester
          .getTopLeft(find.byKey(const ValueKey('rich-bidi-card')))
          .dy;
      final mainY = tester
          .getTopLeft(find.byKey(const ValueKey('rich-main-card')))
          .dy;
      expect(bidiY, lessThan(mainY));

      await _mount(
        tester,
        _spec(
          'platforms.rich_formats',
          stage: 'overflow',
          group: 'ecosystem35',
        ),
        builder: buildExtPlatformEcosystem64,
      );
      final overY = tester
          .getTopLeft(find.byKey(const ValueKey('rich-overflow-card')))
          .dy;
      final mainY2 = tester
          .getTopLeft(find.byKey(const ValueKey('rich-main-card')))
          .dy;
      expect(overY, lessThan(mainY2));
    });

    testWidgets('platforms.all35_matrix: main (35) vs overseas (16) vs domestic (19)', (
      tester,
    ) async {
      await _mount(
        tester,
        _spec('platforms.all35_matrix', stage: 'main', group: 'ecosystem35'),
        builder: buildExtPlatformEcosystem64,
      );
      expect(
        tester
            .state<NumberFlow64State>(
              find.byKey(const ValueKey('all35-count-flow')),
            )
            .displayedParts
            .raw,
        '35 个直播源',
      );

      await _mount(
        tester,
        _spec(
          'platforms.all35_matrix',
          stage: 'overseas',
          group: 'ecosystem35',
        ),
        builder: buildExtPlatformEcosystem64,
      );
      expect(
        tester
            .state<NumberFlow64State>(
              find.byKey(const ValueKey('all35-count-flow')),
            )
            .displayedParts
            .raw,
        '16 个直播源',
      );

      await _mount(
        tester,
        _spec(
          'platforms.all35_matrix',
          stage: 'domestic',
          group: 'ecosystem35',
        ),
        builder: buildExtPlatformEcosystem64,
      );
      expect(
        tester
            .state<NumberFlow64State>(
              find.byKey(const ValueKey('all35-count-flow')),
            )
            .displayedParts
            .raw,
        '19 个直播源',
      );
    });
  });

  group('Interactive controls across portrait discussion & 35-platform ecosystem', () {
    testWidgets('room.zone4_tabs clears unread on jump-to-latest & adds SC', (
      tester,
    ) async {
      final events = await _mount(
        tester,
        _spec('room.zone4_tabs', width: 800, height: 700),
        builder: buildExtPortraitDiscussion64,
      );
      await tester.tap(find.byKey(const ValueKey('zone4-jump-latest')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('zone4-jump-latest')), findsNothing);
      expect(events.toasts.last, contains('最新弹幕'));

      await tester.tap(find.byKey(const ValueKey('zone4-add-sc')));
      await tester.pumpAndSettle();
      expect(
        tester
            .state<NumberFlow64State>(
              find.byKey(const ValueKey('zone4-sc-flow')),
            )
            .displayedParts
            .raw,
        '4 条未读 SC',
      );
    });

    testWidgets('room.vpn_live_slot opens tray and runs 1-tap failover', (
      tester,
    ) async {
      final events = await _mount(
        tester,
        _spec('room.vpn_live_slot', width: 1024, height: 768),
        builder: buildExtPortraitDiscussion64,
      );
      await tester.tap(find.byKey(const ValueKey('vpn-slot-chip')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('vpn-slot-tray')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('vpn-slot-failover-btn')));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pumpAndSettle();
      expect(find.text('VPN 29ms'), findsWidgets);
      expect(events.toasts.last, contains('HK-BGP-04'));
    });

    testWidgets('platforms.all35_matrix filters capability & navigates site.<id>', (
      tester,
    ) async {
      final events = await _mount(
        tester,
        _spec(
          'platforms.all35_matrix',
          stage: 'overseas',
          width: 1280,
          height: 800,
          group: 'ecosystem35',
        ),
        builder: buildExtPlatformEcosystem64,
      );
      await tester.tap(find.byKey(const ValueKey('all35-site-twitch')));
      await tester.pumpAndSettle();
      expect(events.navs, ['site.twitch']);
      expect(events.toasts.last, contains('Twitch'));
    });
  });
}
