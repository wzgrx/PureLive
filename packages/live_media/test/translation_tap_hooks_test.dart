import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:test/test.dart';

final class _FakeFlvSource implements FlvPacketSource {
  new(this._packets);

  final List<Uint8List> _packets;
  var _index = 0;

  @override
  Future<Uint8List?> next() async => _index < _packets.length ? _packets[_index++] : null;

  @override
  Future<void> cancel() async {}
}

final class _FakeHlsUpstream implements HlsUpstream {
  new(this._responses);

  final Map<String, Uint8List> _responses;

  @override
  Future<HlsUpstreamResponse> get(Uri url, Map<String, String> headers) async {
    final bytes = _responses[url.path];
    if (bytes == null) {
      return HlsUpstreamResponse(status: HttpStatus.notFound, url: url, body: const Stream.empty());
    }
    return HlsUpstreamResponse(status: HttpStatus.ok, url: url, body: Stream.value(bytes), contentLength: bytes.length);
  }

  @override
  void close() {}
}

void main() {
  group('FLV passive zero-copy audio tag observer', () {
    test('observer receives zero-copy payload and exceptions never break stream', () async {
      final audioPayload = Uint8List.fromList([0xAF, 0x01, 0x21, 0x10, 0x04, 0x60]);
      final videoPayload = Uint8List.fromList([0x17, 0x01, 0x00, 0x00, 0x00, 0xAA]);
      final packets = <Uint8List>[
        FlvTag.fileHeader(),
        FlvTag.build(type: FlvTag.video, timestamp: 0, data: videoPayload),
        FlvTag.build(type: FlvTag.audio, timestamp: 1000, data: audioPayload),
        FlvTag.build(type: FlvTag.audio, timestamp: 1021, data: audioPayload),
      ];

      final emitted = <Uint8List>[];
      final observed = <({int ts, Uint8List payload})>[];
      var throwFirst = true;

      final splicer =
          FlvSplicer(
            line: const LivePlayLine('https://example.com/live.flv'),
            open: (_) async => _FakeFlvSource(packets),
            renew: (_) => Future.error(StateError('unused')),
            emit: emitted.add,
          )..setAudioTagObserver((ts, payload) {
            if (throwFirst) {
              throwFirst = false;
              throw StateError('observer failure must be isolated');
            }
            observed.add((ts: ts, payload: Uint8List.fromList(payload)));
          });

      await splicer.run();
      expect(emitted.length, 4);
      expect(observed.length, 1);
      expect(observed.single.ts, 1021);
      expect(observed.single.payload, audioPayload);
    });
  });

  group('HLS passive segment observer via LoopbackRelay', () {
    test('observes served segments with parsed sequence and duration without affecting HTTP delivery', () async {
      const playlist = '#EXTM3U\n#EXT-X-MEDIA-SEQUENCE:42\n#EXTINF:2.5,\nseg42.ts\n';
      final segBytes = Uint8List.fromList(List<int>.generate(188, (i) => i == 0 ? 0x47 : (i & 0xFF)));

      final relay = await LoopbackRelay.start(
        hlsUpstream: (_) => _FakeHlsUpstream({
          '/live/index.m3u8': Uint8List.fromList(utf8.encode(playlist)),
          '/live/seg42.ts': segBytes,
        }),
      );

      final observed = <HlsObservedSegment>[];
      final input = relay.openHls(const LivePlayLine('https://cdn.example/live/index.m3u8'), site: 'test');
      (input as RelayStreamObserverControl).setHlsSegmentObserver(observed.add);

      final client = HttpClient();
      try {
        final plReq = await client.getUrl(input.uri);
        final plResp = await plReq.close();
        final rewritten = await utf8.decoder.bind(plResp).join();
        final segUrl = const LineSplitter().convert(rewritten).firstWhere((l) => l.startsWith('http://'));

        final segReq = await client.getUrl(Uri.parse(segUrl));
        final segResp = await segReq.close();
        final received = <int>[];
        await segResp.forEach(received.addAll);

        expect(received, segBytes);
        expect(observed.length, 1);
        expect(observed.single.sequence, 42);
        expect(observed.single.durationUs, 2500000);
        expect(observed.single.bytes, segBytes);
      } finally {
        client.close(force: true);
        await input.close();
        await relay.close();
      }
    });
  });
}
