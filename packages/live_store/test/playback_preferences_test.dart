import 'dart:convert';
import 'dart:io';

import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:test/test.dart';

import 'support.dart';

final _room = LiveRoom(platform: 'bilibili', roomId: '1');
const _quality = LivePlayQuality(quality: '超清', id: 250, data: 'request-secret-marker');
const _line = LivePlayLine(
  'https://media.example/live?token=url-secret-marker',
  lineId: 'cdn-b',
  format: StreamFormat.flv,
);

void main() {
  test('empty preferences preserve global defaults and explicit options match by identity, not position', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    expect(store.settings.get(Settings.rememberRoomPlaybackSelection), isTrue);
    expect(store.playbackPreferences.of(_room).qualityIndex([_quality]), isNull);
    await store.playbackPreferences.rememberQuality(_room, _quality);
    await store.playbackPreferences.rememberLine(_room, _line);
    final choice = store.playbackPreferences.of(_room);
    expect(choice.qualityIndex([const LivePlayQuality(quality: 'new', id: 999), _quality]), 1);
    expect(choice.qualityIndex([const LivePlayQuality(quality: '超清', id: 999)]), isNull);
    expect(
      choice.matchesLine(
        const LivePlayLine('https://renewed.example/new?token=changed', lineId: 'cdn-b', format: StreamFormat.flv),
      ),
      isTrue,
    );
    expect(
      choice.matchesLine(const LivePlayLine('https://media.example/same', lineId: 'cdn-c', format: StreamFormat.flv)),
      isFalse,
    );
    expect(choice.matchesLine(const LivePlayLine('https://media.example/same')), isFalse);
    expect(
      RoomPlaybackPreferences.qualityKey(const LivePlayQuality(quality: 'tier', id: {'id': 1, 'kind': 'live'})),
      RoomPlaybackPreferences.qualityKey(const LivePlayQuality(quality: 'renamed', id: {'kind': 'live', 'id': 1})),
      reason: 'Map insertion order is not platform selection identity',
    );
  });

  test('concurrent cells serialize room and field updates, and independent reset preserves other choices', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    final other = LiveRoom(platform: 'huya', roomId: '2');
    await Future.wait([
      store.playbackPreferences.rememberQuality(_room, _quality),
      store.playbackPreferences.rememberLine(_room, _line),
      store.playbackPreferences.rememberQuality(other, _quality),
    ]);
    expect(store.playbackPreferences.of(_room).qualityIndex([_quality]), 0);
    expect(store.playbackPreferences.of(_room).matchesLine(_line), isTrue);
    await store.playbackPreferences.resetQuality(_room);
    expect(store.playbackPreferences.of(_room).qualityIndex([_quality]), isNull);
    expect(store.playbackPreferences.of(_room).matchesLine(_line), isTrue);
    expect(store.playbackPreferences.of(other).qualityIndex([_quality]), 0);
    await store.playbackPreferences.resetLine(_room);
    expect(store.settings.get(Settings.roomPlaybackPreferences), hasLength(1));
  });

  test('global-only mode keeps dormant choices and ignores automatic/manual write attempts until enabled', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    await store.playbackPreferences.rememberQuality(_room, _quality);
    await store.settings.set(Settings.rememberRoomPlaybackSelection, false);
    await store.playbackPreferences.rememberQuality(_room, const LivePlayQuality(quality: '流畅', id: 80));
    expect(store.playbackPreferences.of(_room).qualityIndex([_quality]), isNull);
    expect(store.playbackPreferences.stored(_room).qualityIndex([_quality]), 0);
    await store.settings.set(Settings.rememberRoomPlaybackSelection, true);
    expect(store.playbackPreferences.of(_room).qualityIndex([_quality]), 0);
    await store.playbackPreferences.clear();
    expect(store.settings.get(Settings.roomPlaybackPreferences), isEmpty);
    expect(store.settings.get(Settings.preferResolution), '原画');
  });

  test('private IPTV identities, request data, URL and headers never persist as preference plaintext', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    final room = LiveRoom(platform: 'iptv', roomId: 'https://private.example/watch?token=room-secret-marker');
    await store.playbackPreferences.rememberQuality(room, _quality);
    await store.playbackPreferences.rememberLine(room, _line);
    final raw = jsonEncode(
      await store.database
          .rows('SELECT value FROM settings WHERE key = ?', [Settings.roomPlaybackPreferences.key])
          .then((rows) => rows.single.read<String>('value')),
    );
    for (final marker in ['https:', 'example', 'secret-marker', '超清', 'cdn-b', 'token']) {
      expect(raw, isNot(contains(marker)));
    }
    final backup = jsonEncode(await BackupService(store).exportAll());
    expect(backup, isNot(contains('secret-marker')));
    expect(store.settings.get(Settings.roomPlaybackPreferences).keys.single, matches(RegExp(r'^[a-f0-9]{64}$')));
  });

  test('real file reopen keeps explicit choices and reset removes only playback overrides', () async {
    final folder = Directory.systemTemp.createTempSync('purelive-playback-preferences-');
    addTearDown(() => folder.deleteSync(recursive: true));
    var store = await LiveStore.open(folder, cipher: const FakeCipher());
    await store.playbackPreferences.rememberQuality(_room, _quality);
    await store.playbackPreferences.rememberLine(_room, _line);
    await store.settings.set(Settings.preferResolution, '流畅');
    await store.close();
    store = await LiveStore.open(folder, cipher: const FakeCipher());
    addTearDown(() => store.close());
    expect(store.playbackPreferences.of(_room).qualityIndex([_quality]), 0);
    expect(store.playbackPreferences.of(_room).matchesLine(_line), isTrue);
    await store.playbackPreferences.reset(_room);
    expect(store.playbackPreferences.of(_room).qualityIndex([_quality]), isNull);
    expect(store.settings.get(Settings.preferResolution), '流畅');
  });

  test(
    'two real stores merge stale-cache room edits and an empty-map clear invalidates older intent transactionally',
    () async {
      final folder = Directory.systemTemp.createTempSync('purelive-playback-two-windows-');
      final first = await LiveStore.open(folder, cipher: const FakeCipher(), shared: true);
      final second = await LiveStore.open(folder, cipher: const FakeCipher(), shared: true);
      addTearDown(() async {
        await first.close();
        await second.close();
        folder.deleteSync(recursive: true);
      });
      final other = LiveRoom(platform: 'huya', roomId: 'other');
      final firstToken = first.playbackPreferences.capture(_room, quality: true);
      await second.playbackPreferences.rememberQuality(other, _quality);
      await first.playbackPreferences.rememberQuality(_room, _quality, token: firstToken);
      expect(first.playbackPreferences.stored(_room).qualityIndex([_quality]), 0);
      expect(
        first.playbackPreferences.stored(other).qualityIndex([_quality]),
        0,
        reason: 'Stale cache must not overwrite another window room',
      );
      await first.playbackPreferences.clear();
      final pending = first.playbackPreferences.capture(_room, quality: true);
      await second.playbackPreferences.clear();
      await first.playbackPreferences.rememberQuality(_room, _quality, token: pending);
      expect(
        first.playbackPreferences.stored(_room).quality,
        isNull,
        reason: 'Even a second empty-map clear must fence an older open',
      );
      final next = first.playbackPreferences.capture(_room, quality: true);
      await second.playbackPreferences.resetQuality(other);
      await first.playbackPreferences.rememberQuality(_room, _quality, token: next);
      expect(
        first.playbackPreferences.stored(_room).qualityIndex([_quality]),
        0,
        reason: 'Resetting another room cannot cancel this manual intent',
      );
      expect(jsonEncode(await BackupService(first).exportAll()), isNot(contains('roomPlaybackPreferenceEpochs')));
    },
  );

  test(
    'resetAll clears actual registered user keys from another window while preserving internal and unknown rows',
    () async {
      final folder = Directory.systemTemp.createTempSync('purelive-resetall-stale-cache-');
      final first = await LiveStore.open(folder, cipher: const FakeCipher(), shared: true);
      final second = await LiveStore.open(folder, cipher: const FakeCipher(), shared: true);
      addTearDown(() async {
        await first.close();
        await second.close();
        folder.deleteSync(recursive: true);
      });
      final token = first.playbackPreferences.capture(_room, quality: true);
      await second.settings.set(Settings.preferResolution, '流畅');
      await second.settings.set(Settings.videoFitIndex, 3);
      await second.settings.set(Settings.watchJournalEnabled, true);
      await second.settings.set(Settings.tvMultiviewLayout, 'quad');
      await second.playbackPreferences.rememberQuality(_room, _quality);
      await second.database.write(
        {StoreTables.settings},
        () => second.database.run('INSERT OR REPLACE INTO settings (key,value) VALUES (?,?)', [
          'unknown-retained-legacy-setting',
          jsonEncode('retained'),
        ]),
      );
      expect(first.settings.isSet(Settings.preferResolution), isFalse);
      expect(first.settings.isSet(Settings.roomPlaybackPreferences), isFalse);
      await first.settings.resetAll();
      await first.settings.reload();
      expect(first.settings.get(Settings.preferResolution), '原画');
      expect(first.settings.get(Settings.videoFitIndex), 0);
      expect(first.settings.get(Settings.watchJournalEnabled), isFalse);
      expect(first.settings.get(Settings.roomPlaybackPreferences), isEmpty);
      expect(first.settings.get(Settings.tvMultiviewLayout), 'quad');
      await first.settings.set(Settings.videoFitIndex, 2);
      await second.settings.reset(Settings.videoFitIndex);
      expect(
        first.settings.get(Settings.videoFitIndex),
        2,
        reason: 'The first cache intentionally predates the external delete',
      );
      await first.settings.resetAll();
      expect(
        first.settings.get(Settings.videoFitIndex),
        0,
        reason: 'Reset must also clear cached known keys that no longer have a DB row',
      );

      final retained = await first.database.rows('SELECT value FROM settings WHERE key=?', [
        'unknown-retained-legacy-setting',
      ]);
      expect(jsonDecode(retained.single.read<String>('value')), 'retained');
      expect(first.settings.get(Settings.roomPlaybackPreferenceEpochs)['global'], isA<String>());
      await first.playbackPreferences.rememberQuality(_room, _quality, token: token);
      expect(first.playbackPreferences.stored(_room).quality, isNull);
    },
  );
}
