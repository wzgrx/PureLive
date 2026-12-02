import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/search/search_history.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/rooms/share_code.dart';
import 'package:pure_live/tv/pages/tv_search_page.dart';

import '../../support.dart';

final class _Site extends LiveSite with LiveSiteLinks {
  final calls = <String>[];
  @override
  String get id => 'bilibili';
  @override
  String get name => 'Test';
  @override
  String? roomIdFromUrl(String url) =>
      Uri.tryParse(url)?.host == 'bilibili.test' ? Uri.parse(url).pathSegments.last : null;
  @override
  Future<List<LiveRoom>> searchRooms(String keyword, {int page = 1, int pageSize = 30}) async {
    calls.add(keyword);
    return [];
  }
}

void main() {
  setUpAll(loadStrings);
  for (final kind in ['room', 'code', 'media', 'keyword']) {
    testWidgets('TV unified input $kind preserves navigation and keyword history boundaries', (tester) async {
      tester.view
        ..physicalSize = const Size(1280, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final services = (await tester.runAsync(testServices))!;
      addTearDown(services.close);
      final site = _Site();
      final rooms = <LiveRoom>[];
      final oldToast = AppNavigator.toast;
      AppNavigator.toast = (_) {};
      addTearDown(() => AppNavigator.toast = oldToast);
      final text = switch (kind) {
        'room' => 'https://bilibili.test/99',
        'code' => encodeRoomShareCode(LiveRoom(platform: 'bilibili', roomId: '88')),
        'media' => 'udp://239.1.2.3:1234',
        _ => 'ordinary words',
      };
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appServicesProvider.overrideWithValue(services),
            sitesProvider.overrideWithValue(SiteRegistry({'bilibili': () => site})),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: TvSearchPane(initial: text, openRoom: (r) async => rooms.add(r)),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await tester.pump();
      final history = SearchHistory(services.store.meta);
      await tester.runAsync(history.load);
      if (kind == 'keyword') {
        expect(site.calls, ['ordinary words']);
        expect(history.words, ['ordinary words']);
        expect(rooms, isEmpty);
      } else {
        expect(site.calls, isEmpty);
        expect(history.words, isEmpty);
        expect(rooms, hasLength(1));
        expect(rooms.single.platform, kind == 'media' ? 'iptv' : 'bilibili');
      }
      history.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
