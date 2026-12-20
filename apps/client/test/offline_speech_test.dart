import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:astra/translation_host.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter_test/flutter_test.dart';

// This exercises transport ordering and ownership, not recognition quality.
void _echoWorker(List<Object> init) async {
  final parent = init.first as SendPort;
  final receive = ReceivePort();
  parent.send(receive.sendPort);
  var start = 0, count = 0;
  await for (final command in receive) {
    if (command == null) break;
    final rows = <(int, int, int, int, String, bool)>[];
    if (command == 'finish') {
      rows.add((++count, 1, start, start + 100000, 'final', true));
    } else {
      final (bytes, pts, _, preview) = command as (TransferableTypedData, int, bool, bool);
      if (bytes.materialize().lengthInBytes != 3200) break;
      start = pts;
      if (preview) rows.add((count + 1, 1, start, start + 100000, 'partial', false));
    }
    parent.send((rows, 1000));
  }
  receive.close();
}

void main() {
  const epoch = TranslationEpoch();
  SpeechRequest request({bool recording = false, String language = 'en'}) =>
      SpeechRequest(epoch: epoch, mode: SpeechMode.streamingAsr,
        sourceLanguage: language, recording: recording);
  TimedAudioFrame frame(int t, {bool stale = false}) => TimedAudioFrame(
    epoch: stale ? epoch.nextSession() : epoch,
    sequence: t, mediaStartUs: MediaTimeUs(t), durationUs: 100000,
    data: Uint8List(3200), format: AudioFormat.pcm16kMono,
  );
  OfflineSpeechProvider provider() => OfflineSpeechProvider(
    worker: _echoWorker, paths: () async => {'tokens.txt': 'fixture'},
    languages: const ['en'],
  );

  test('live input retains one lease across utterances, recording closes at EOF', () async {
    final speech = provider();
    addTearDown(speech.stop);
    expect(speech.estimatedCentsPerMinute, 0);
    final live = await speech.open(request());
    final events = live.events.toList();
    await expectLater(speech.open(request(recording: true)), throwsA(
        isA<TranslationError>().having((e) => e.kind, 'kind', TranslationErrorKind.overloaded)));
    await live.send(frame(10, stale: true));
    await live.send(frame(8000000));
    await live.finishInput();
    await live.send(frame(12000000));
    await live.finishInput();
    await live.cancel();
    final rows = await events;
    expect(rows.whereType<SpeechPartial>().length, 2);
    final finals = rows.whereType<SpeechFinal>().toList();
    expect(finals.map((f) => f.startUs?.us), [8000000, 12000000]);
    expect(finals.last.detectedLanguage, 'en');
    expect(finals.first.utteranceId, isNot(finals.last.utteranceId));

    final recording = await speech.open(request(recording: true));
    final cues = recording.events.toList();
    await recording.send(frame(4000000));
    await recording.finishInput();
    expect((await cues).single, isA<SpeechFinal>());
    expect(speech.busy, isFalse);
  });

  test('heat limits previews and trials without losing the live final', () async {
    var hot = false, critical = false;
    final speech = OfflineSpeechProvider(
      worker: _echoWorker, paths: () async => {'tokens.txt': 'fixture'},
      languages: const ['en'], allowPreview: () => !hot,
      allowStart: ({required bool live}) => live ? !critical : !hot,
    );
    addTearDown(speech.stop);
    final live = await speech.open(request());
    final events = live.events.toList();
    await live.send(frame(100000));
    hot = true;
    speech.restrictForHeat(critical: false);
    await live.send(frame(200000));
    await live.finishInput();
    critical = true;
    speech.restrictForHeat(critical: true);
    final rows = await events;
    expect(rows.whereType<SpeechPartial>().length, 1);
    expect(rows.last, isA<SpeechFinal>());
    expect((await speech.testConnection()).errorKind, TranslationErrorKind.overloaded);
    await expectLater(speech.open(request()), throwsA(isA<TranslationError>()));
    critical = false;
    await expectLater(speech.open(request(recording: true)), throwsA(isA<TranslationError>()));
    hot = false;
    expect((await speech.testConnection()).ok, isTrue);
  });

  test('health probe reserves before verification, stop closes an idle stream', () async {
    final files = Completer<Map<String, String>?>();
    final speech = OfflineSpeechProvider(
      worker: _echoWorker, paths: () => files.future, languages: const ['en'],
    );
    addTearDown(speech.stop);
    final checking = speech.testConnection();
    expect(speech.busy, isTrue);
    final blocked = await speech.testConnection();
    expect(blocked.errorKind, TranslationErrorKind.overloaded);
    await speech.stop();
    files.complete({'tokens.txt': 'fixture'});
    expect((await checking).errorKind, TranslationErrorKind.cancelled);
    expect(speech.busy, isFalse);
    expect((await speech.testConnection()).ok, isTrue);
    final live = await speech.open(request());
    final events = live.events.toList();
    await speech.stop();
    expect(await events, isEmpty);
    expect(speech.busy, isFalse);
  });

  test('unknown language and cancellation during disk verification release the lease', () async {
    final files = Completer<Map<String, String>?>();
    final speech = OfflineSpeechProvider(
      worker: _echoWorker, paths: () => files.future, languages: const ['en'],
    );
    await expectLater(speech.open(request(language: 'ko')), throwsA(
        isA<TranslationError>().having((e) => e.kind, 'kind', TranslationErrorKind.unsupportedLanguage)));
    final token = TranslationCancelToken();
    final opening = speech.open(SpeechRequest(epoch: epoch,
        mode: SpeechMode.streamingAsr, cancelToken: token));
    token.cancel();
    files.complete({'tokens.txt': 'fixture'});
    await expectLater(opening, throwsA(
        isA<TranslationError>().having((e) => e.kind, 'kind', TranslationErrorKind.cancelled)));
    expect(speech.busy, isFalse);
  });
}
