import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_ui/live_ui.dart';
import 'package:live_vod/live_vod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/app/video_catalog.dart';
import 'package:pure_live/app/vod.dart';
import 'package:pure_live/features/video_catalog/video_catalog_page.dart';
import 'package:pure_live/shared/rooms/archive/archive_public_site.dart';
import 'package:pure_live/shared/rooms/archive/archive_recording.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';

import '../../features/live_play/live_play_support.dart';
import '../../support.dart';

const _selectedId = '5191956058485481810';
const _selectedTitle = 'Kwai selected public video';
const _media = 'https://aws-br-cdn.kwai.net/upic/selected.mp4';

final class _KwaiHttp implements LiveHttp {
  final requests = <LiveRequest>[];
  @override
  Future<LiveResponse> send(LiveRequest request) async {
    requests.add(request);
    return LiveResponse(
      status: 200,
      url: request.url,
      bytes: utf8.encode(
        jsonEncode({
          'result': 1,
          'feeds': [
            if (request.url.path.endsWith('/slides'))
              {'photo_id_str': '5191956058485481811', 'caption': 'Unselected recommendation'},
            {
              'photo_id_str': _selectedId,
              'caption': _selectedTitle,
              'user_name': 'Public author',
              'main_mv_urls': [
                {'url': _media},
              ],
            },
          ],
        }),
      ),
    );
  }

  @override
  Future<LiveStreamedResponse> open(LiveRequest request) async {
    requests.add(request);
    return LiveStreamedResponse(
      status: 206,
      url: request.url,
      headers: const {
        'content-type': ['video/mp4'],
      },
      body: Stream.value([0, 0, 0, 24, 102, 116, 121, 112, ...List.filled(1016, 0)]),
    );
  }

  @override
  void close() {}
}

void main() {
  setUpAll(loadStrings);
  test('overseas Kwai is a separate HTTP video source without a guest browser and keeps public progress', () async {
    final services = await testServices();
    final container = ProviderContainer(
      overrides: [
        appServicesProvider.overrideWithValue(services),
        publicGuestOperationProvider.overrideWithValue(null),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await services.close();
    });
    final catalogs = container.read(videoCatalogSourcesProvider);
    expect(catalogs['kwai'], isA<KwaiVideoCatalog>());
    expect(catalogs['kwai']!.site, 'kwai');
    expect(catalogs['kuaishou']!.site, 'kuaishou');
    expect(identical(catalogs['kwai'], catalogs['kuaishou']), isFalse);
    expect(container.read(publicVideoSourcesProvider)['kwai'], same(catalogs['kwai']));
    expect(container.read(publicVideoProgressProvider).containsKey('kwai'), isTrue);
    expect(platformName('kwai'), '海外 Kwai');
  });
  test('archive-only presenter is admitted only for registered public metadata and cannot resolve Live', () async {
    const video = PublicWebVideo(site: 'kwai', id: _selectedId, title: _selectedTitle);
    const selection = ArchiveSelection(
      recording: ArchiveRecording(video, title: _selectedTitle, cover: '', date: null, duration: Duration.zero),
    );
    expect(PublicVideoArchiveSite.forSelection(selection, const {}), isNull);
    final source = KwaiVideoCatalog(_KwaiHttp());
    final site = PublicVideoArchiveSite.forSelection(selection, {'kwai': source})!;
    expect(
      PublicVideoArchiveSite.forSelection(
        ArchiveSelection(
          recording: selection.recording,
          room: LiveRoom(platform: 'elsewhere', roomId: 'room'),
        ),
        {'kwai': source},
      ),
      isNull,
    );
    expect(site.id, 'kwai');
    expect(site.name, '海外 Kwai');
    await expectLater(site.getRoomDetail(roomId: 'archive-$_selectedId'), throwsA(isA<StreamUnavailable>()));
    const unsupported = ArchiveSelection(
      recording: ArchiveRecording(
        DouyuVodVideo(id: 'ordinary', title: 'Unsupported'),
        title: '',
        cover: '',
        date: null,
        duration: Duration.zero,
      ),
    );
    expect(PublicVideoArchiveSite.forSelection(unsupported, {'kwai': source}), isNull);
  });

  testWidgets('Kwai selected catalog item opens the shared on-demand player without a LiveSite', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    final http = _KwaiHttp();
    final source = KwaiVideoCatalog(http);
    final engine = FakeEngine();
    final session = fakeSession(engine);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 5));
      // The page releases its runtime after unmount. Advance both the fake
      // frame queue and real SQLite/stream callbacks while awaiting that same
      // disposal, without changing the production retirement barrier.
      var done = false;
      Object? failure;
      StackTrace? trace;
      await tester.runAsync(() async {
        unawaited(
          () async {
            await session.dispose();
            await services.close();
          }().then(
            (_) => done = true,
            onError: (Object error, StackTrace stack) {
              failure = error;
              trace = stack;
              done = true;
            },
          ),
        );
      });
      for (var i = 0; i < 10 && !done; i++) {
        await tester.pump();
        await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      }
      expect(done, isTrue, reason: 'The original runtime/store disposal must drain');
      if (failure case final error?) Error.throwWithStackTrace(error, trace!);
    });
    expect(services.sites.maybeOf('kwai'), isNull);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appServicesProvider.overrideWithValue(services),
            videoCatalogSourcesProvider.overrideWithValue({'kwai': source}),
            beforeArchivePlaybackProvider.overrideWithValue(() async {}),
            playbackSessionFactoryProvider.overrideWithValue(({config}) => session),
          ],
          child: MaterialApp(
            theme: const LiveTheme().light,
            builder: (context, child) =>
                MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
            home: const PublicVideoCatalogPage(),
          ),
        ),
      );
      await tester.pump();
      await Future<void>.delayed(const Duration(seconds: 1));
      await tester.pump();
    });
    expect(find.text('海外 Kwai'), findsOneWidget);
    expect(find.text(_selectedTitle), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text(_selectedTitle));
      await tester.pump();
      await Future<void>.delayed(const Duration(seconds: 1));
      await tester.pump();
    });
    expect(engine.opens, hasLength(1), reason: 'A video-only source must not require an unrelated LiveSite');
    expect(engine.opens.single.uri.toString(), _media);
    expect(http.requests.where((r) => r.url.path.endsWith('/slides')), hasLength(1));
    expect(http.requests.where((r) => r.url.host == 'aws-br-cdn.kwai.net').single.headers['range'], 'bytes=0-1023');
    expect(engine.opens.single.onDemand, isTrue);
  });
}
