import 'dart:async';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_application/astra_application.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter_test/flutter_test.dart';

final room = Room(RoomId('local', '1'), name: 'A', title: 'Live');

final class Example implements Source, VariantSource {
  final pending = Completer<StreamInfo>();
  @override
  String get id => 'local';
  @override
  String get title => 'local';
  @override
  Set<Capability> get capabilities => {Capability.playback};
  @override
  Room? recognize(String text) => null;
  @override
  Future<List<Room>> browse({String keyword = '', int page = 1}) async => [];
  @override
  Future<StreamInfo> resolve(Room r) async => StreamInfo(r, [
    for (final host in ['a', 'b', 'c', 'd'])
      Line(
        Uri.https(host + '.invalid', '/index'),
        codec: host == 'a' ? 'hevc' : 'avc',
      ),
  ]);
  @override
  Future<StreamInfo> variant(
    Room r, {
    required String level,
    required String route,
    required String codec,
  }) => pending.future;
}

class Output implements Decoder {
  Output(this.fail);
  final bool fail;
  bool disposed = false;
  @override
  Future<void> open(Line line) async {
    if (fail) throw const Failure(Problem.decoder, 'No video');
  }

  @override
  Future<void> get rendered => Future.value();
  @override
  Future<void> volume(double percent) async {}
  @override
  Stream<Failure> get failures => const Stream.empty();
  @override
  Future<void> pause(bool paused) async {}
  @override
  Future<void> close() async {
    disposed = true;
  }
}

void main() {
  test('decoder fallback stops after one software retry and two alternate sources, no false watch', () async {
    final db = RoomStore.open(':memory:');
    addTearDown(db.close);
    final devices = <Output>[];
    int soft = 0;
    Output make() {
      expect(devices.every((d) => d.disposed), isTrue);
      final d = Output(true);
      devices.add(d);
      return d;
    }

    final player = WatchSession(
      Catalog([Example()]),
      db,
      make,
      () {},
      software: () {
        soft++;
        return make();
      },
    );
    await player.enter(room);
    await Future<void>.delayed(Duration.zero);
    expect(soft, 1);
    expect(devices.length, 4);
    expect(player.stage, Stage.failed);
    expect(db.history, isEmpty);
    await player.dispose();
    expect(devices.every((d) => d.disposed), isTrue);
  });
  test(
    'late quality response cannot replace a manual line or a new room',
    () async {
      final db = RoomStore.open(':memory:');
      addTearDown(db.close);
      db.setPreference('preferredVideoCodec', 'h264');
      final provider = Example();
      var attempts = 0;
      final player = WatchSession(
        Catalog([provider]),
        db,
        () => Output(attempts++ == 0),
        () {},
      );
      await player.enter(room);
      await Future<void>.delayed(Duration.zero);
      expect(player.selected, 2);
      expect(player.stage, Stage.playing);
      final late = player.changeVariant(level: 'high');
      await player.choose(3);
      provider.pending.complete(await provider.resolve(room));
      await late;
      expect(player.selected, 3);
      expect(db.history.single.id, room.id);
      await player.dispose();
    },
  );
}
