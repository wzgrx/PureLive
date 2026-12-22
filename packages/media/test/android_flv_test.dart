import 'dart:async';
import 'dart:io';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:astra_media/android_flv.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('one FLV reader, playback-paced AAC, and no delivery to a retired lease', () async {
    expect(AndroidFlvPipe.accepts(Uri.parse('https://a.yximgs.com/one.flv')), isTrue);
    expect(AndroidFlvPipe.accepts(Uri.parse('https://a.yximgs.com.other.test/one.flv')), isFalse);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    addTearDown(() => client.close(force: true));
    var requests = 0;
    final resume = Completer<void>();
    final header = [70, 76, 86, 1, 5, 0, 0, 0, 9, 0, 0, 0, 0];
    List<int> tag(int time, int kind, List<int> payload) => [
      8, 0, 0, payload.length + 2, 0, time >> 8, time & 255, 0, 0, 0, 0,
      0xaf, kind, ...payload, 0, 0, 0, payload.length + 13,
    ];
    final first = [...header, ...tag(0, 0, [0x11, 0x90]), ...tag(4000, 1, [1]), ...tag(4600, 1, [2])];
    final last = tag(4700, 1, [3]);
    server.listen((req) async {
      requests++;
      req.response.bufferOutput = false;
      req.response.add(first);
      await req.response.flush();
      await resume.future;
      req.response.add(last);
      await req.response.close();
    });
    var clock = Duration.zero;
    final pipe = await AndroidFlvPipe.bind(
      Line(Uri.parse('http://127.0.0.1:${server.port}/test.flv')), () => clock);
    addTearDown(pipe.close);
    const request = AudioRequest(epoch: TranslationEpoch());
    pipe.attach(1, request);
    final bytes = <int>[];
    final ready = Completer<void>();
    final response = await (await client.getUrl(pipe.entry)).close();
    final finished = response.forEach((data) {
      bytes.addAll(data);
      if (!ready.isCompleted && bytes.length >= first.length) ready.complete();
    });
    await ready.future;
    expect(pipe.pull(1)['units'], [[0, [1]]]);
    expect(pipe.pull(1)['units'], isEmpty);
    pipe.attach(2, request);
    pipe.detach(1);
    expect(() => pipe.pull(1), throwsStateError);
    clock = const Duration(milliseconds: 700);
    resume.complete();
    await finished;
    expect(pipe.pull(2)['units'], [[700000, [3]]]);
    pipe.detach(2);
    expect(() => pipe.pull(2), throwsStateError);
    expect(bytes, [...first, ...last]);
    final duplicate = await (await client.getUrl(pipe.entry)).close();
    expect(duplicate.statusCode, HttpStatus.notFound);
    await duplicate.drain<void>();
    expect(requests, 1);
  });
}
