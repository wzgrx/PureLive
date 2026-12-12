import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:astra_application/astra_application.dart';
import 'package:astra_media/astra_media.dart';
import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_providers/astra_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MpvDecoder.initialize();
  final file = Platform.environment['ASTRA_TEST_MEDIA']!;
  final store = RoomStore.open(':memory:');
  final room = DirectSource.media(Uri.file(file));
  final active = ValueNotifier<MpvDecoder?>(null);
  late final WatchSession session;
  session = WatchSession(
    Catalog([const DirectSource()]),
    store,
    () => MpvDecoder(hardware: false),
    () {
      active.value = session.active as MpvDecoder?;
      stdout.writeln(
        'STATE ' +
            session.stage.name +
            ' history=' +
            store.history.length.toString(),
      );
    },
  );
  runApp(
    MaterialApp(
      home: Scaffold(
        body: ValueListenableBuilder(
          valueListenable: active,
          builder: (_, d, child) => d?.display() ?? const SizedBox(),
        ),
      ),
    ),
  );
  await WidgetsBinding.instance.endOfFrame;
  store.favorite(room, true);
  await session.enter(store.favorites.single);
  var passed = false;
  try {
    final player = active.value?.player;
    if (player != null && session.stage == Stage.playing) {
      await Future<void>.delayed(const Duration(milliseconds: 800));
      final state = player.state;
      final engine = active.value!;
      final audio = await engine.property("current-ao");
      stdout.writeln(
        "OUTPUT " +
            audio +
            " hwdec=" +
            await engine.property("hwdec-current") +
            " size=" +
            engine.controller.rect.value.toString(),
      );
      stdout.writeln(
        'MEDIA width=' +
            state.width.toString() +
            ' height=' +
            state.height.toString() +
            ' audio=' +
            state.audioParams.sampleRate.toString() +
            ' position=' +
            state.position.toString(),
      );
      passed =
          audio.isNotEmpty &&
          audio != "null" &&
          state.width == 640 &&
          state.height == 360 &&
          state.position > Duration.zero &&
          state.audioParams.sampleRate != null;
    }
  } finally {
    await session.leave();
    passed =
        passed && session.active == null && store.history.single.id == room.id;
    store.close();
    stdout.writeln('PROBE ' + (passed ? 'PASS' : 'FAIL'));
    exit(passed ? 0 : 1);
  }
}
