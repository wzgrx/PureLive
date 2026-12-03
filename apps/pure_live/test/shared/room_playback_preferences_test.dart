import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/features/multiview/logic/multiview_controller.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/playback_preferences.dart';

import '../features/live_play/live_play_support.dart';
import '../features/multiview/multiview_support.dart';
import '../support.dart';

class _Site extends RoomsSite implements LivePlayUrlResolver {
  List<String> lineOrder = ['a', 'b'];

  @override
  Future<LivePlayUrlResolution> resolvePlayUrlsRaw({
    required LiveRoom detail,
    required LivePlayQuality quality,
  }) async => LivePlayUrlResolution.lines([
    for (final id in lineOrder)
      LivePlayLine('https://$id.example/${quality.selectionId}.flv', lineId: id, format: StreamFormat.flv),
  ]);
}

LiveRoomController _roomController(LiveStore store, _Site site, PlaybackSession session, {List<String>? toasts}) =>
    LiveRoomController(
      room: pickRoom('1'),
      site: site,
      session: session,
      danmaku: FakeDanmaku(),
      danmakuSupported: false,
      store: store,
      refreshInterval: Duration.zero,
      toast: toasts?.add,
    );

Future<void> _drain(LiveStore store) async {
  await pumpEventQueue();
  await store.playbackPreferences.drained;
}

void main() {
  setUpAll(loadStrings);

  test(
    'issue226 explicit quality and stable line survive a rebuilt room controller and reordered fresh response',
    () async {
      final store = await LiveStore.memory(cipher: FakeCipher());
      final site = _Site();
      var session = fakeSession(FakeEngine());
      var owner = _roomController(store, site, session);
      addTearDown(() async {
        owner.dispose();
        await session.dispose();
        await store.close();
      });
      await owner.start();
      await owner.selectQuality(1);
      await owner.selectLine(1);
      await _drain(store);
      expect(owner.qualities[owner.qualityIndex].selectionId, 250);
      expect(session.state.line?.lineId, 'b');
      owner.dispose();
      await session.dispose();
      site
        ..qualities = [site.qualities[2], site.qualities[0], site.qualities[1]]
        ..lineOrder = ['new', 'a', 'b'];
      session = fakeSession(FakeEngine());
      owner = _roomController(store, site, session);
      await owner.start();
      expect(owner.qualities[owner.qualityIndex].selectionId, 250);
      expect(session.state.line?.lineId, 'b');
      expect(session.plan!.sources, hasLength(3), reason: 'Remembering a line must retain other recovery candidates');
      await store.settings.set(Settings.rememberRoomPlaybackSelection, false);
      await owner.load();
      expect(owner.qualities[owner.qualityIndex].selectionId, 10000);
      expect(session.state.line?.lineId, 'new');
      await store.settings.set(Settings.rememberRoomPlaybackSelection, true);
      await owner.load();
      expect(owner.qualities[owner.qualityIndex].selectionId, 250);
      expect(session.state.line?.lineId, 'b');
    },
  );

  test('issue226 removed remembered line uses current default and independent reset applies global quality', () async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    final site = _Site();
    final session = fakeSession(FakeEngine());
    final owner = _roomController(store, site, session);
    addTearDown(() async {
      owner.dispose();
      await session.dispose();
      await store.close();
    });
    await owner.start();
    await owner.selectQuality(1);
    await owner.selectLine(1);
    await _drain(store);
    site.lineOrder = ['replacement', 'a'];
    await owner.load();
    expect(session.state.line?.lineId, 'replacement', reason: 'Never treat old numeric position as line identity');
    await store.settings.set(Settings.preferResolution, '流畅');
    await owner.resetQualityPreference();
    expect(owner.qualities[owner.qualityIndex].selectionId, 80);
    expect(store.playbackPreferences.stored(owner.room).line, isNotNull);
    await owner.resetLinePreference();
    expect(store.playbackPreferences.stored(owner.room).line, isNull);
  });

  test('manual choice is saved only on actual playing and a disposed pending owner cannot save late events', () async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    final site = _Site();
    final engine = FakeEngine();
    final session = fakeSession(engine);
    final owner = _roomController(store, site, session);
    addTearDown(() async {
      owner.dispose();
      await session.dispose();
      await store.close();
    });
    await owner.start();
    engine.onOpen = (_) async {};
    await owner.selectQuality(1);
    await _drain(store);
    expect(store.playbackPreferences.stored(owner.room).quality, isNull);
    engine
      ..emit(const EngineBuffering(buffering: false))
      ..emit(const EnginePlaying(playing: true));
    await _drain(store);
    expect(session.state.status, PlaybackStatus.playing);
    expect(store.playbackPreferences.stored(owner.room).qualityIndex(site.qualities), 1);
    await owner.selectQuality(2);
    owner.dispose();
    engine
      ..emit(const EngineBuffering(buffering: false))
      ..emit(const EnginePlaying(playing: true));
    await _drain(store);
    expect(store.playbackPreferences.stored(owner.room).qualityIndex(site.qualities), 1);
  });

  test('a retired manual line capture cannot pin a fallback source or a replacement plan', () async {
    final engine = FakeEngine()..onOpen = (_) async {};
    final session = fakeSession(engine);
    var saves = 0;
    final capture = PlaybackPreferenceCapture(session: session, current: () => true);
    addTearDown(() async {
      capture.dispose();
      await session.dispose();
    });
    final plan = PlaybackPlan(sources: const [LineSource(LivePlayLine('https://a.example/a.flv'))]);
    capture.arm(plan: plan, save: () async => saves++);
    await session.open(PlaybackRequest(site: 'bilibili', plan: plan));
    final replacement = PlaybackPlan(sources: const [LineSource(LivePlayLine('https://b.example/b.flv'))]);
    await session.open(PlaybackRequest(site: 'bilibili', plan: replacement));
    engine.emit(const EnginePlaying(playing: true));
    await pumpEventQueue();
    expect(saves, 0);
  });

  for (final reset in ['clear', 'off-on']) {
    test('pending manual choice cannot revive after $reset while opening', () async {
      final store = await LiveStore.memory(cipher: FakeCipher());
      final site = _Site();
      final engine = FakeEngine();
      final session = fakeSession(engine);
      final owner = _roomController(store, site, session);
      addTearDown(() async {
        owner.dispose();
        await session.dispose();
        await store.close();
      });
      await owner.start();
      engine.onOpen = (_) async {};
      await owner.selectQuality(1);
      expect(session.state.status, isNot(PlaybackStatus.playing));
      if (reset == 'clear') {
        await store.playbackPreferences.clear();
      } else {
        await store.settings.set(Settings.rememberRoomPlaybackSelection, false);
        await store.settings.set(Settings.rememberRoomPlaybackSelection, true);
      }
      engine
        ..emit(const EngineBuffering(buffering: false))
        ..emit(const EnginePlaying(playing: true));
      await _drain(store);
      expect(session.state.status, PlaybackStatus.playing);
      expect(store.playbackPreferences.stored(owner.room).quality, isNull);
    });
  }

  test('issue270 TV cell options persist without rooms and clearing fit back to global survives a new owner', () async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    final site = _Site();
    MultiviewController create() => MultiviewController(
      siteOf: (_) => site,
      newSession: () => fakeSession(FakeEngine()),
      danmakuFor: (_) => FakeDanmaku(),
      danmakuSupports: (_) => false,
      store: store,
      persistSession: false,
      cellOptionsKey: 'generated.tv.options',
    );
    var owner = create();
    addTearDown(() async {
      owner.dispose();
      await owner.retirement;
      await store.close();
    });
    await owner.start();
    await owner.assign(0, pickRoom('1'));
    owner
      ..setCellFit(0, 2)
      ..setFillAvailable(enabled: true);
    await pumpEventQueue();
    final saved = jsonDecode((await store.meta.get('generated.tv.options'))!) as Map<String, Object?>;
    expect(saved.keys, isNot(contains('rooms')));
    expect(saved.keys, isNot(contains('layout')));
    owner.dispose();
    await owner.retirement;
    owner = create();
    await owner.start();
    expect(owner.fitIndexFor(0), 2);
    expect(owner.fillAvailable, isTrue);
    expect(owner.savedRooms, isEmpty);
    expect(owner.cells.every((cell) => cell.stage == CellStage.empty), isTrue);
    owner.setCellFit(0, null);
    await pumpEventQueue();
    owner.dispose();
    await owner.retirement;
    await store.settings.set(Settings.videoFitIndex, 3);
    owner = create();
    await owner.start();
    expect(owner.cells.first.fitIndex, isNull);
    expect(owner.fitIndexFor(0), 3);
    var notified = 0;
    owner.addListener(() => notified++);
    await store.settings.set(Settings.videoFitIndex, 4);
    await pumpEventQueue();
    expect(notified, greaterThan(0), reason: 'Following global fit must notify already-mounted TV/mobile views');
    expect(owner.fitIndexFor(0), 4);
  });

  test('read-only preference write failure keeps the playing stream and reports only a generic failure', () async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    final site = _Site();
    final engine = FakeEngine();
    final session = fakeSession(engine);
    final toasts = <String>[];
    final owner = _roomController(store, site, session, toasts: toasts);
    addTearDown(() async {
      owner.dispose();
      await session.dispose();
      await store.close();
    });
    await owner.start();
    await owner.selectQuality(1);
    await _drain(store);
    final opens = engine.opens.length;
    await store.database.run('PRAGMA query_only=ON');
    try {
      await owner.resetQualityPreference();
      expect(session.state.status, PlaybackStatus.playing);
      expect(engine.opens, hasLength(opens));
      expect(store.playbackPreferences.stored(owner.room).qualityIndex(site.qualities), 1);
      expect(toasts.last, i18n('playback_room_preferences_failed'));
      await owner.selectQuality(owner.qualityIndex);
      expect(toasts, hasLength(2));
      expect(session.state.status, PlaybackStatus.playing);
    } finally {
      await store.database.run('PRAGMA query_only=OFF');
    }
  });
}
