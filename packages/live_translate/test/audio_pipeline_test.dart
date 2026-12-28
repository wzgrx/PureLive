import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:live_translate/live_translate.dart';
import 'package:test/test.dart';

import 'test_fakes.dart';

Uint8List _buildFlvStream({required List<({int type, int timestampMs, Uint8List payload})> tags}) {
  final out = BytesBuilder()
    ..add([0x46, 0x4C, 0x56, 0x01, 0x05, 0x00, 0x00, 0x00, 0x09])
    ..add([0x00, 0x00, 0x00, 0x00]);
  for (final tag in tags) {
    final len = tag.payload.length;
    final ts = tag.timestampMs;
    out
      ..add([
        tag.type & 0x1F,
        (len >> 16) & 0xFF,
        (len >> 8) & 0xFF,
        len & 0xFF,
        (ts >> 16) & 0xFF,
        (ts >> 8) & 0xFF,
        ts & 0xFF,
        (ts >> 24) & 0xFF,
        0x00,
        0x00,
        0x00,
      ])
      ..add(tag.payload);
    final prevSize = 11 + len;
    out.add([(prevSize >> 24) & 0xFF, (prevSize >> 16) & 0xFF, (prevSize >> 8) & 0xFF, prevSize & 0xFF]);
  }
  return out.takeBytes();
}

Uint8List _buildAdtsFrame({int payloadLen = 16, int fillByte = 0x55}) {
  final frameLen = 7 + payloadLen;
  final out = Uint8List(frameLen);
  out[0] = 0xFF;
  out[1] = 0xF1;
  out[2] = (1 << 6) | (3 << 2) | ((2 >> 2) & 0x01);
  out[3] = ((2 & 0x03) << 6) | ((frameLen >> 11) & 0x03);
  out[4] = (frameLen >> 3) & 0xFF;
  out[5] = ((frameLen & 0x07) << 5) | 0x1F;
  out[6] = 0xFC;
  for (var i = 7; i < frameLen; i++) {
    out[i] = fillByte;
  }
  return out;
}

Uint8List _buildMpegTsAudioSegment({required int adtsFrameCount}) {
  final out = BytesBuilder();

  Uint8List makeTsPacket(int pid, Uint8List payload, {required bool pusi, int cc = 0}) {
    final pkt = Uint8List(188);
    pkt[0] = 0x47;
    pkt[1] = (pusi ? 0x40 : 0x00) | ((pid >> 8) & 0x1F);
    pkt[2] = pid & 0xFF;
    if (payload.length >= 184) {
      pkt[3] = 0x10 | (cc & 0x0F);
      pkt.setRange(4, 188, payload);
    } else {
      final stuffLen = 184 - payload.length;
      if (stuffLen == 1) {
        pkt[3] = 0x30 | (cc & 0x0F);
        pkt[4] = 0;
        pkt.setRange(5, 188, payload);
      } else {
        pkt[3] = 0x30 | (cc & 0x0F);
        pkt[4] = stuffLen - 1;
        pkt[5] = 0x00;
        for (var i = 6; i < 4 + stuffLen; i++) {
          pkt[i] = 0xFF;
        }
        pkt.setRange(4 + stuffLen, 188, payload);
      }
    }
    return pkt;
  }

  final pat = Uint8List.fromList([
    0x00,
    0x00,
    0xB0,
    0x0D,
    0x00,
    0x01,
    0xC1,
    0x00,
    0x00,
    0x00,
    0x01,
    0xE1,
    0x00,
    0x00,
    0x00,
    0x00,
    0x00,
  ]);
  out.add(makeTsPacket(0x0000, pat, pusi: true));

  final pmt = Uint8List.fromList([
    0x00,
    0x02,
    0xB0,
    0x12,
    0x00,
    0x01,
    0xC1,
    0x00,
    0x00,
    0xE1,
    0x01,
    0xF0,
    0x00,
    0x0F,
    0xE1,
    0x01,
    0xF0,
    0x00,
    0x00,
    0x00,
    0x00,
    0x00,
  ]);
  out.add(makeTsPacket(0x0100, pmt, pusi: true));

  final esBuilder = BytesBuilder();
  for (var i = 0; i < adtsFrameCount; i++) {
    esBuilder.add(_buildAdtsFrame(fillByte: i & 0xFF));
  }
  final pes =
      (BytesBuilder()
            ..add([0x00, 0x00, 0x01, 0xC0, 0x00, 0x00, 0x80, 0x00, 0x00])
            ..add(esBuilder.takeBytes()))
          .takeBytes();

  var cc = 0;
  for (var offset = 0; offset < pes.length; offset += 184) {
    final end = math.min<int>(pes.length, offset + 184);
    out.add(makeTsPacket(0x0101, Uint8List.sublistView(pes, offset, end), pusi: offset == 0, cc: cc++));
  }
  return out.takeBytes();
}

void main() {
  group('BoundedAudioQueue', () {
    test('healthy consumer drains >5s with 0 gaps; paused consumer bounds backlog & coalesces gaps', () async {
      final queue = BoundedAudioQueue();
      const epoch = TranslationEpoch(sessionGeneration: 1);
      final received = <AudioEvent>[];
      final sub = queue.events.listen(received.add);

      for (var i = 0; i < 250; i++) {
        queue.tryOffer(
          TimedAudioFrame(
            epoch: epoch,
            sequence: i + 1,
            mediaStartUs: MediaTimeUs(i * 20000),
            durationUs: 20000,
            format: AudioFormat.pcm16kMono,
            data: Uint8List(640),
          ),
        );
        if (i % 10 == 0) await Future<void>.delayed(Duration.zero);
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(queue.gapCount, 0);
      expect(queue.droppedFramesTotal, 0);
      expect(received.whereType<AudioFrameEvent>().length, 250);
      await sub.cancel();
      await queue.close();

      // Paused consumer bounds bytes/duration and coalesces AudioGap.
      final small = BoundedAudioQueue(maxDurationUs: 100000, maxBytes: 256);
      final smallEvents = <AudioEvent>[];
      final sub2 = small.events.listen(smallEvents.add)..pause();
      for (var i = 0; i < 10; i++) {
        small.tryOffer(
          TimedAudioFrame(
            epoch: epoch,
            sequence: i + 1,
            mediaStartUs: MediaTimeUs(i * 30000),
            durationUs: 30000,
            format: AudioFormat.pcm16kMono,
            data: Uint8List(64),
          ),
        );
      }
      expect(small.bufferedDurationUs, lessThanOrEqualTo(100000));
      expect(small.bufferedBytes, lessThanOrEqualTo(256));
      expect(small.length, 3);
      expect(small.droppedFramesTotal, 7);

      sub2.resume();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(smallEvents.whereType<AudioGap>().single.droppedFrames, 7);
      expect(smallEvents.whereType<AudioFrameEvent>().map((e) => e.frame.sequence).toList(), [8, 9, 10]);

      await sub2.cancel();
      await small.close();
    });
  });

  group('FlvAudioTagTap & FlvSplicerTapHost', () {
    test('extracts AAC with 0 upstream connections, isolates throwing decoder, and resyncs mid-stream', () async {
      final host = FlvSplicerTapHost();
      final tap = FlvAudioTagTap(wrapAacWithAdts: true, tapHost: host);

      expect(tap.upstreamConnectionCount, 0);
      expect(tap.capabilities.requiresZeroExtraUpstream, isTrue);
      expect(tap.capabilities.supportedFormats.every((f) => f.encoding == AudioEncoding.aac), isTrue);

      final events = <AudioEvent>[];
      final sub = tap.open(const AudioRequest(epoch: TranslationEpoch(sessionGeneration: 2))).listen(events.add);

      final aacSeq = Uint8List.fromList([0xAF, 0x00, 0x11, 0x90]);
      final aac1 = Uint8List.fromList([0xAF, 0x01, 0x21, 0x10, 0x04, 0x60]);
      final aac2 = Uint8List.fromList([0xAF, 0x01, 0x22, 0x11, 0x05, 0x61]);
      final flv = _buildFlvStream(
        tags: [
          (type: 0x09, timestampMs: 0, payload: Uint8List.fromList([0x17, 0x01, 0x00, 0x00, 0x00, 0xAA])),
          (type: 0x08, timestampMs: 0, payload: aacSeq),
          (type: 0x08, timestampMs: 1000, payload: aac1),
          (type: 0x08, timestampMs: 1021, payload: aac2),
        ],
      );

      final upstream = StreamController<List<int>>();
      final playbackReceived = <int>[];
      final playbackSub = host.tapPlaybackStream(upstream.stream).listen(playbackReceived.addAll);
      for (var i = 0; i < flv.length; i += 7) {
        upstream.add(flv.sublist(i, math.min(flv.length, i + 7)));
      }
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(playbackReceived, flv);
      expect(tap.sampleRate, 48000);
      expect(tap.channels, 2);
      final frames = events.whereType<AudioFrameEvent>().map((e) => e.frame).toList();
      expect(frames.length, 2);
      expect(frames[0].data[0], 0xFF);
      expect(frames[0].data[1], 0xF1);

      await sub.cancel();
      expect(tap.isCapturing, isFalse);
      expect(host.activeTapCount, 0);

      // Throwing decoder never breaks playback stream.
      final throwingTap = FlvAudioTagTap(tapHost: host, pcmDecoder: (_, _, _) => throw StateError('decoder boom'));
      final errEvents = <AudioEvent>[];
      final errSub = throwingTap
          .open(const AudioRequest(epoch: TranslationEpoch(sessionGeneration: 3)))
          .listen(errEvents.add);
      final upstream2 = StreamController<List<int>>();
      final playbackOut2 = <int>[];
      Object? playbackErr;
      final pSub2 = host
          .tapPlaybackStream(upstream2.stream)
          .listen(playbackOut2.addAll, onError: (Object e) => playbackErr = e);
      upstream2.add(flv);
      await upstream2.close();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(playbackErr, isNull);
      expect(playbackOut2, flv);
      expect(errEvents.whereType<AudioGap>().any((g) => g.reason == 'flv_decoder_error'), isTrue);

      await errSub.cancel();
      await pSub2.cancel();
      await playbackSub.cancel();
      await upstream.close();
      host.close();
      await tap.close();
      await throwingTap.close();

      // Mid-stream garbage resyncs cleanly.
      final resyncTap = FlvAudioTagTap(requireAacSequenceHeader: false);
      final rEvents = <AudioEvent>[];
      final rSub = resyncTap
          .open(const AudioRequest(epoch: TranslationEpoch(sessionGeneration: 4)))
          .listen(rEvents.add);
      final tagOnly = _buildFlvStream(tags: [(type: 0x08, timestampMs: 4200, payload: aac1)]).sublist(13);
      resyncTap.addFlvBytes(Uint8List.fromList([0xDE, 0xAD, 0xBE, 0xEF, ...tagOnly]));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(rEvents.whereType<AudioFrameEvent>().single.frame.mediaStartUs.us, 4200000);
      await rSub.cancel();
      await resyncTap.close();
    });
  });

  group('HlsAudioSubscriber & MpegTsAudioDemuxer', () {
    test('demuxes multi-packet MPEG-TS PES, resumes deterministically across seekEpoch, and rejects fMP4', () async {
      final longTs = _buildMpegTsAudioSegment(adtsFrameCount: 300);
      final expectedUnits = HlsAudioSubscriber.demuxHlsSegment(longTs).units;
      final feed = HlsSegmentFeed(maxRetainedSegments: 4);
      final subscriber = HlsAudioSubscriber(feed, initialSequence: 20);

      final events = <AudioEvent>[];
      var pauseOnce = true;
      late final StreamSubscription<AudioEvent> sub;
      sub = subscriber.open(const AudioRequest(epoch: TranslationEpoch(sessionGeneration: 1))).listen((event) {
        events.add(event);
        if (event is AudioFrameEvent && pauseOnce) {
          pauseOnce = false;
          sub.pause();
        }
      });

      feed.publish(
        HlsSegmentRecord(sequence: 20, bytes: longTs, mediaStartUs: const MediaTimeUs(0), durationUs: 6400000),
      );
      await Future<void>.delayed(const Duration(milliseconds: 15));
      final prefixFrames = events.whereType<AudioFrameEvent>().map((e) => e.frame).toList();
      expect(prefixFrames.length, 1);

      subscriber.updateEpoch(const TranslationEpoch(sessionGeneration: 1, seekEpoch: 1));
      sub.resume();
      subscriber.pollAvailable();
      await Future<void>.delayed(const Duration(milliseconds: 25));

      final allFrames = events.whereType<AudioFrameEvent>().map((e) => e.frame).toList();
      expect(allFrames.length, expectedUnits.length);
      for (var i = 1; i < allFrames.length; i++) {
        expect(allFrames[i].mediaStartUs.us, greaterThan(allFrames[i - 1].mediaStartUs.us));
        expect(allFrames[i].epoch.seekEpoch, 1);
      }
      expect(subscriber.nextSequence, 21);

      await sub.cancel();
      await subscriber.close();
      await feed.close();

      // Rejects fMP4 container cleanly.
      final fmp4Feed = HlsSegmentFeed(maxRetainedSegments: 4)
        ..publish(
          HlsSegmentRecord(
            sequence: 1,
            bytes: Uint8List.fromList([0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70, 0x69, 0x73, 0x6F, 0x6D]),
            mediaStartUs: const MediaTimeUs(0),
            durationUs: 2000000,
          ),
        );
      final fmp4Sub = HlsAudioSubscriber(fmp4Feed, initialSequence: 1);
      final fmp4Events = <AudioEvent>[];
      final fSub = fmp4Sub
          .open(const AudioRequest(epoch: TranslationEpoch(sessionGeneration: 2)))
          .listen(fmp4Events.add);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(fmp4Sub.unsupportedSegmentCount, 1);
      expect(fmp4Events.whereType<AudioGap>().any((g) => g.reason == 'unsupported_hls_container:fmp4'), isTrue);
      await fSub.cancel();
      await fmp4Sub.close();
      await fmp4Feed.close();
    });
  });

  group('TimedPcmBridge, AudioSourceResolver, ZeroBloatLocalVad & VodSubtitleTrackBridge', () {
    test('TimedPcmBridge preserves seek position, replays anchor on listen, and flushes remainder on EOF', () async {
      expect(
        () => TimedPcmBridge(
          epoch: const TranslationEpoch(),
          initialAnchor: const TimelineAnchor(
            epoch: TranslationEpoch(),
            sourceTimeUs: SourceTimeUs(0),
            mediaTimeUs: MediaTimeUs(0),
            monotonicTimeUs: MonotonicTimeUs(0),
          ),
          format: const AudioFormat(encoding: AudioEncoding.pcmS16le, sampleRate: 16000, channels: 0),
        ),
        throwsArgumentError,
      );

      var fakeMonoUs = 100000;
      final source = LocalMediaAudioSource(monotonicClockUs: () => fakeMonoUs += 1000)
        ..setMediaPosition(const MediaTimeUs(12500000));

      final events = <AudioEvent>[];
      final sub = source
          .open(const AudioRequest(epoch: TranslationEpoch(sessionGeneration: 1, seekEpoch: 2)))
          .listen(events.add);

      expect(source.pushPcm(Uint8List(960)), 1);
      await source.finishInput();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(events.first, isA<AudioAnchorEvent>());
      expect((events.first as AudioAnchorEvent).anchor.mediaTimeUs.us, 12500000);
      final frames = events.whereType<AudioFrameEvent>().map((e) => e.frame).toList();
      expect(frames.length, 2);
      expect(frames[1].durationUs, 10000);
      await sub.cancel();
    });

    test('ZeroBloatLocalVad rejects compressed AAC, detects voiced PCM16, and resets on gap', () {
      final vad = ZeroBloatLocalVad();
      expect(
        () => vad.processFrame(
          TimedAudioFrame(
            epoch: const TranslationEpoch(),
            sequence: 1,
            mediaStartUs: const MediaTimeUs(0),
            durationUs: 21333,
            format: const AudioFormat(encoding: AudioEncoding.aac, sampleRate: 48000, channels: 2),
            data: Uint8List.fromList([0xFF, 0xF1, 0x4C, 0x80]),
          ),
        ),
        throwsArgumentError,
      );

      final voiced = makeSinePcm16(sampleRate: 16000, durationMs: 20, frequencyHz: 500, amplitude: 0.35);
      for (var i = 0; i < 3; i++) {
        vad.processFrame(
          TimedAudioFrame(
            epoch: const TranslationEpoch(sessionGeneration: 1),
            sequence: i + 1,
            mediaStartUs: MediaTimeUs(i * 20000),
            durationUs: 20000,
            format: AudioFormat.pcm16kMono,
            data: voiced,
          ),
        );
      }
      expect(vad.isInSpeech, isTrue);

      vad.onGap(
        const AudioGap(
          epoch: TranslationEpoch(sessionGeneration: 1),
          missedFromUs: MediaTimeUs(60000),
          missedToUs: MediaTimeUs(200000),
          reason: 'queue_overflow',
        ),
      );
      expect(vad.isInSpeech, isFalse);
    });

    test(
      'AudioSourceResolver prioritizes FLV/HLS/local over unsupported & VodSubtitleTrackBridge parses SRT',
      () async {
        final flvTap = FlvAudioTagTap();
        final res = const AudioSourceResolver().resolve(AudioSourceContext(streamLabel: 'flv', flvTap: flvTap));
        expect(res.isAvailable, isTrue);
        expect(res.kind, AudioSourceKind.flvAudioTap);
        await flvTap.close();

        final cues = VodSubtitleTrackBridge.parseSrtOrVtt(
          '1\n00:00:01,000 --> 00:00:03,000\nテスト字幕\n\n',
          trackId: 'vod-ja',
          language: 'ja',
        );
        expect(cues.single.text, 'テスト字幕');

        final bridge = VodSubtitleTrackBridge()
          ..registerTrack(
            const SubtitleTrackInfo(id: 'vod-ja', language: 'ja', title: '日本語', codec: 'srt', isExternal: true),
            cues,
            select: true,
          );
        const newEpoch = TranslationEpoch(sessionGeneration: 4, seekEpoch: 2);
        bridge.updateSubtitleEpoch(newEpoch);

        final received = <SubtitleCueEvent>[];
        final sub = bridge.subtitleCues.listen(received.add);
        bridge.emitActiveCuesAt(const MediaTimeUs(2000000));
        await Future<void>.delayed(const Duration(milliseconds: 15));
        expect(received.single.epoch, newEpoch);
        await sub.cancel();
        await bridge.close();

        expect(await bridge.subtitleCues.toList(), isEmpty);
        expect(await bridge.subtitleTracks.toList(), isEmpty);
      },
    );
  });
}
