import 'dart:async';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_application/astra_application.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter_test/flutter_test.dart';

final _room = Room(
  RoomId('local', '7'),
  name: 'Test',
  title: 'Live',
  status: Broadcast.live,
);

class _Ended implements Source {
  @override
  String get id => _room.id.source;
  @override
  Set<Capability> get capabilities => {Capability.playback};
  @override
  Future<StreamInfo> resolve(Room room) async {
    throw const Failure(Problem.offline, '直播场次已变化，请刷新房间');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Recovery implements ArchivePort {
  final scan = Completer<List<CapturedFile>>();
  final saved = CapturedFile(
    '123.mp4',
    _room.id.key,
    'Test',
    DateTime(2026),
    96,
    recovered: true,
  );
  bool published = false;
  @override
  Future<List<CapturedFile>> list() async =>
      published ? [saved] : await scan.future;
  @override
  Future<CapturedFile> remux(CapturedFile file) async {
    published = true;
    return saved;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Live extends _Ended {
  @override
  Future<StreamInfo> resolve(Room room) async =>
      StreamInfo(room, [Line(Uri.https('example.invalid', '/live'))]);
}

class _Interrupted implements ArchivePort, CaptureHandle {
  final _flush = Completer<CapturedFile>();
  final encoding = Completer<void>();
  final publish = Completer<void>();
  final raw = CapturedFile(
    '123.ts',
    _room.id.key,
    'Test',
    DateTime(2026),
    96,
    pendingRemux: true,
  );

  @override
  CaptureHandle begin(
    Room room,
    Line line, {
    required int limit,
    Stream<ChatEvent>? messages,
    required bool gifts,
  }) => this;
  @override
  int get bytes => raw.size;
  @override
  Future<CapturedFile> get result => _flush.future;
  @override
  void stop() => _flush.complete(raw);
  @override
  Future<List<CapturedFile>> list() async => [if (_flush.isCompleted) raw];
  @override
  Future<CapturedFile> remux(CapturedFile file) async {
    encoding.complete();
    await publish.future;
    return CapturedFile('123.mp4', file.roomKey, 'Test', DateTime(2026), 96);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final exit in [false, true]) {
    test(
      'interrupted monitor waits for export or shutdown (exit $exit)',
      () async {
        final library = RoomStore.open(':memory:');
        addTearDown(library.close);
        final archive = _Interrupted();
        final jobs = Recorder(Catalog([_Live()]), library, archive, {});
        addTearDown(() async {
          if (!archive.publish.isCompleted) archive.publish.complete();
          await jobs.dispose();
        });
        await jobs.start(_room);
        jobs.automatic(_room, true);
        final task = jobs.tasks.single;
        final flushed = jobs.changes.firstWhere(
          (_) => task.lastFile == archive.raw.id,
        );
        jobs.interruptForSystem();
        await flushed.timeout(const Duration(seconds: 3));
        expect(archive.encoding.isCompleted, isFalse);
        if (exit) {
          await jobs.prepareExit().timeout(const Duration(seconds: 3));
          expect(archive.encoding.isCompleted, isFalse);
          expect(task.lastFile, archive.raw.id);
          return;
        }
        jobs.resumeAfterSystemInterruption();
        await archive.encoding.future.timeout(const Duration(seconds: 3));
        await jobs.check();
        expect(task.exporting, isTrue);
        expect(task.nextCheck, isNull);
        final ready = jobs.changes.firstWhere(
          (_) => task.lastFile == '123.mp4',
        );
        archive.publish.complete();
        await ready.timeout(const Duration(seconds: 3));
        expect(task.phase, RecordPhase.waiting);
        expect(task.nextCheck, isNotNull);
      },
    );
  }

  test(
    'recovering the old file preserves the failed restart and paused monitors',
    () async {
      final library = RoomStore.open(':memory:');
      addTearDown(library.close);
      final paused = Room(
        RoomId('local', '8'),
        name: 'Paused',
        title: 'Paused',
      );
      library.setPreference('recordJobs', [
        {'room': _room.toJson(), 'open': true, 'writing': true, 'take': '123'},
        {'room': paused.toJson(), 'auto': true, 'paused': true},
      ]);
      library.setPreference('auto_start_on_boot', true);
      final recovery = _Recovery();
      final jobs = Recorder(Catalog([_Ended()]), library, recovery, {});
      addTearDown(jobs.dispose);
      final failed = jobs.changes.firstWhere(
        (_) => jobs[_room.id]?.note == '直播场次已变化，请刷新房间',
      );
      jobs.restore();
      await failed.timeout(const Duration(seconds: 3));
      final published = jobs.changes.firstWhere(
        (_) => jobs[_room.id]?.lastFile == '123.mp4',
      );
      recovery.scan.complete([
        CapturedFile(
          '123.ts.part',
          _room.id.key,
          'Test',
          DateTime(2026),
          128,
          incomplete: true,
          pendingRemux: true,
          recoveryBytes: 96,
        ),
      ]);
      await published.timeout(const Duration(seconds: 3));
      final task = jobs[_room.id]!;
      expect(task.phase, RecordPhase.failed);
      expect(task.note, '直播场次已变化，请刷新房间');
      expect(task.lastFailure, Problem.offline);
      expect(jobs.terminalFailures, 0);
      expect(jobs[paused.id]!.suspended, isTrue);
      expect(jobs.notificationCaptures, isEmpty);
      await jobs.dispose();

      // The app can exit after the failure was saved but before the
      // original file's export receipt was reconciled.
      final rows = library.preference('recordJobs') as List;
      library.setPreference('recordJobs', [
        for (final row in rows)
          if (row['file'] == '123.mp4')
            {...row as Map, 'file': '123.ts.part', 'take': '123'}
          else
            row,
      ]);
      final restored = Recorder(Catalog([_Ended()]), library, recovery, {});
      addTearDown(restored.dispose);
      restored.restore();
      expect(restored[_room.id]!.note, task.note);
      await restored.refresh();
      expect(restored[_room.id]!.note, task.note);
      expect(restored[_room.id]!.lastFile, '123.mp4');
      expect(restored[paused.id]!.suspended, isTrue);
      expect(restored.notificationCaptures, isEmpty);
    },
  );
}
