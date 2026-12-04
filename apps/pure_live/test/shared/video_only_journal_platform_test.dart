import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';

import '../support.dart';

void main() {
  for (final platform in ['kwai', 'instagram']) {
    test('known video-only $platform records locally without becoming a live platform', () async {
      final now = DateTime.utc(2026, 12, 4, 8);
      final store = await LiveStore.memory(cipher: FakeCipher(), now: () => now);
      addTearDown(store.close);
      await store.settings.set(Settings.watchJournalEnabled, true);
      expect(SiteIds.isSupported(platform), isFalse);
      final room = LiveRoom(platform: platform, roomId: 'archive-generated-1', title: 'Generated video');
      await store.watchJournal.record(
        room: room,
        at: now,
        kind: WatchJournalKind.started,
        session: 'generated-$platform',
      );
      await store.watchJournal.record(
        room: room,
        at: now.add(const Duration(seconds: 1)),
        kind: WatchJournalKind.stopped,
        session: 'generated-$platform',
        reason: WatchStopReason.closed,
      );
      final rows = await store.watchJournal.list();
      expect(rows, hasLength(2));
      expect(rows.map((row) => row.kind).toSet(), {WatchJournalKind.started, WatchJournalKind.stopped});
      expect(rows.every((row) => row.platform == platform), isTrue);
      expect(SiteIds.isSupported(platform), isFalse);
    });
  }
  test('video-only journal remains disabled by default and arbitrary platform is rejected', () async {
    final at = DateTime.utc(2026, 12, 4, 8);
    final store = await LiveStore.memory(cipher: FakeCipher(), now: () => at);
    addTearDown(store.close);
    expect(store.watchJournal.enabled, isFalse);
    for (final platform in ['kwai', 'instagram']) {
      await store.watchJournal.record(
        room: LiveRoom(platform: platform, roomId: 'generated'),
        at: at,
        kind: WatchJournalKind.started,
        session: 'disabled-$platform',
      );
    }
    expect(await store.watchJournal.list(), isEmpty);
    await store.settings.set(Settings.watchJournalEnabled, true);
    await store.watchJournal.record(
      room: LiveRoom(platform: 'unregistered-generated', roomId: 'generated'),
      at: at,
      kind: WatchJournalKind.started,
      session: 'unknown',
    );
    expect(await store.watchJournal.list(), isEmpty);
  });
}
