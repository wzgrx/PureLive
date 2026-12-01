import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_player/live_player.dart';
import 'package:live_vod/live_vod.dart';
import 'package:pure_live/shared/rooms/archive/huya_archive_controller.dart';
import 'package:pure_live/shared/rooms/archive/part_archive_controller.dart';

import '../../features/live_play/live_play_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('opaque public ids keep the exact part, fresh source and independent resume position', () async {
    const id = 'public_ABC-123';
    String? saved;
    var revision = 0;
    final progress = HuyaArchiveProgress(
      read: () async => saved,
      write: (v) async => saved = v,
      idPattern: r'^[A-Za-z0-9_-]{1,128}:[1-9][0-9]{0,5}$',
    );
    PartArchiveController<PublicVideoPart, PublicVideoQuality> create(FakeEngine engine) => PartArchiveController(
      site: 'kuaishou',
      recordingId: id,
      session: fakeSession(engine),
      progress: progress,
      loadParts: (requested, {cancel}) async {
        expect(requested, id);
        revision++;
        return [
          PublicVideoPart(
            id: '$id:1',
            title: 'Ordinary',
            duration: const Duration(minutes: 3),
            qualities: [
              PublicVideoQuality(
                id: 'default',
                label: 'Default',
                url: 'https://example.test/video.mp4?revision=$revision',
              ),
            ],
          ),
        ];
      },
      qualitiesOf: (part) => part.qualities,
      lineFor: (q) => LivePlayLine(q.url, format: q.format, headers: q.headers),
    );
    final firstEngine = FakeEngine();
    final first = create(firstEngine);
    await first.open(id);
    expect(first.error, isNull);
    expect(firstEngine.opens.single.uri.query, 'revision=1');
    firstEngine.emit(const EnginePosition(Duration(seconds: 20)));
    await pumpEventQueue();
    await first.record();
    first.dispose();
    await first.retirement;
    expect(jsonDecode(saved!), isNotNull);
    expect(saved, contains('$id:1'));
    expect(saved, isNot(contains('https:')));
    final secondEngine = FakeEngine();
    final second = create(secondEngine);
    await second.open(id);
    expect(secondEngine.opens.single.uri.query, 'revision=2');
    expect(secondEngine.opens.single.start, const Duration(seconds: 20));
    await expectLater(second.open('${id}x:1'), throwsA(isA<NotFound>()));
    await expectLater(second.open('$id:0'), throwsA(isA<NotFound>()));
    expect(secondEngine.opens, hasLength(1));
    second.dispose();
    await second.retirement;
  });
}
