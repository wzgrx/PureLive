import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:astra_media/android_playback_audio.dart';
import 'package:astra_media/audio_pipeline.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:astra_media/subtitle_bridge.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _buildFlvStream({
  required List<({int type, int timestampMs, Uint8List payload})> tags,
}) {
  final out = BytesBuilder();
  out.add([0x46, 0x4C, 0x56, 0x01, 0x05, 0x00, 0x00, 0x00, 0x09]);
  out.add([0x00, 0x00, 0x00, 0x00]);
  for (final tag in tags) {
    final len = tag.payload.length;
    final ts = tag.timestampMs;
    out.add([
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
    ]);
    out.add(tag.payload);
    final prevSize = 11 + len;
    out.add([
      (prevSize >> 24) & 0xFF,
      (prevSize >> 16) & 0xFF,
      (prevSize >> 8) & 0xFF,
      prevSize & 0xFF,
    ]);
  }
  return out.takeBytes();
}

/// Builds a valid ADTS AAC frame (48kHz stereo, 7-byte header + [payloadLen] raw bytes).
Uint8List _buildAdtsFrame({int payloadLen = 16, int fillByte = 0x55}) {
  final frameLen = 7 + payloadLen;
  final out = Uint8List(frameLen);
  out[0] = 0xFF;
  out[1] = 0xF1; // MPEG-4, no CRC
  // profile=AAC-LC(1), freqIdx=3 (48kHz), chanCfg=2 (stereo)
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

/// Builds an MPEG-TS segment containing PAT, PMT (audio PID 0x0101, stream_type 0x0F ADTS AAC),
/// and a multi-packet PES carrying [adtsFrameCount] ADTS frames (~21.33 ms each).
Uint8List _buildMpegTsAudioSegment({required int adtsFrameCount}) {
  final out = BytesBuilder();

  Uint8List makeTsPacket(
    int pid,
    Uint8List payload, {
    required bool pusi,
    int cc = 0,
  }) {
    final pkt = Uint8List(188);
    pkt[0] = 0x47;
    pkt[1] = (pusi ? 0x40 : 0x00) | ((pid >> 8) & 0x1F);
    pkt[2] = pid & 0xFF;
    if (payload.length >= 184) {
      pkt[3] = 0x10 | (cc & 0x0F); // payload only
      pkt.setRange(4, 188, payload, 0);
    } else {
      final stuffLen = 184 - payload.length;
      if (stuffLen == 1) {
        pkt[3] = 0x30 | (cc & 0x0F);
        pkt[4] = 0; // 0 extra bytes after length field
        pkt.setRange(5, 188, payload, 0);
      } else {
        pkt[3] = 0x30 | (cc & 0x0F);
        pkt[4] = stuffLen - 1;
        pkt[5] = 0x00;
        for (var i = 6; i < 4 + stuffLen; i++) {
          pkt[i] = 0xFF;
        }
        pkt.setRange(4 + stuffLen, 188, payload, 0);
      }
    }
    return pkt;
  }

  // PAT (PID 0x0000): program 1 -> PMT PID 0x0100
  final pat = Uint8List.fromList([
    0x00, // pointer_field
    0x00, // table_id = PAT
    0xB0, 0x0D, // section_length = 13
    0x00, 0x01, // transport_stream_id
    0xC1, 0x00, 0x00,
    0x00, 0x01, // program_number = 1
    0xE1, 0x00, // PMT PID = 0x0100
    0x00, 0x00, 0x00, 0x00, // CRC placeholder
  ]);
  out.add(makeTsPacket(0x0000, pat, pusi: true));

  // PMT (PID 0x0100): stream_type 0x0F (ADTS AAC) -> PID 0x0101
  final pmt = Uint8List.fromList([
    0x00, // pointer_field
    0x02, // table_id = PMT
    0xB0, 0x12, // section_length = 18
    0x00, 0x01, // program_number
    0xC1, 0x00, 0x00,
    0xE1, 0x01, // PCR PID
    0xF0, 0x00, // program_info_length = 0
    0x0F, // stream_type = ADTS AAC
    0xE1, 0x01, // elementary PID = 0x0101
    0xF0, 0x00, // ES_info_length = 0
    0x00, 0x00, 0x00, 0x00, // CRC placeholder
  ]);
  out.add(makeTsPacket(0x0100, pmt, pusi: true));

  // Build one multi-packet audio PES (stream_id 0xC0) holding all ADTS frames
  final esBuilder = BytesBuilder();
  for (var i = 0; i < adtsFrameCount; i++) {
    esBuilder.add(_buildAdtsFrame(payloadLen: 16, fillByte: (i & 0xFF)));
  }
  final es = esBuilder.takeBytes();
  final pesBuilder = BytesBuilder()
    ..add([0x00, 0x00, 0x01, 0xC0, 0x00, 0x00, 0x80, 0x00, 0x00])
    ..add(es);
  final pes = pesBuilder.takeBytes();

  // Split PES across multiple 184-byte TS packets on PID 0x0101
  var cc = 0;
  for (var offset = 0; offset < pes.length; offset += 184) {
    final end = math.min<int>(pes.length, offset + 184);
    out.add(
      makeTsPacket(
        0x0101,
        Uint8List.sublistView(pes, offset, end),
        pusi: offset == 0,
        cc: cc++,
      ),
    );
  }
  return out.takeBytes();
}

Uint8List _generateSinePcm16({
  required int sampleRate,
  required int durationMs,
  required double frequencyHz,
  required double amplitude,
}) {
  final count = (sampleRate * durationMs) ~/ 1000;
  final bytes = Uint8List(count * 2);
  final view = ByteData.sublistView(bytes);
  for (var i = 0; i < count; i++) {
    final v =
        math.sin(2.0 * math.pi * frequencyHz * i / sampleRate) * amplitude;
    view.setInt16(
      i * 2,
      (v * 32767.0).round().clamp(-32768, 32767),
      Endian.little,
    );
  }
  return bytes;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Media3 starts only on listen and releases the same output and token on cancel', () async {
    const port = MethodChannel('test/astra/pcm');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final stopped = Completer<Map<Object?, Object?>>();
    final calls = <String>[];
    int? token;
    messenger.setMockMethodCallHandler(port, (call) async {
      calls.add(call.method);
      final args = call.arguments as Map<Object?, Object?>;
      switch (call.method) {
        case 'pcmStart':
          expect(args['id'], 71);
          expect(args['rate'], 24000);
          token = args['token'] as int;
          return null;
        case 'pcmRead':
          return [[2500000, Uint8List(1920), false]];
        case 'pcmStop':
          stopped.complete(args);
          return null;
        default:
          throw StateError(call.method);
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(port, null));
    final source = AndroidPlaybackAudio(() async => 71, channel: port);
    addTearDown(source.close);
    final stream = source.open(const AudioRequest(
      epoch: TranslationEpoch(sessionGeneration: 4),
      preferredFormat: AudioFormat.pcm24kMono,
    ));
    expect(calls, isEmpty);
    final frames = await stream.where((e) => e is AudioFrameEvent)
        .cast<AudioFrameEvent>().take(2).toList().timeout(const Duration(seconds: 3));
    expect(frames.map((e) => e.frame.mediaStartUs.us), [2500000, 2520000]);
    expect(frames.first.frame.data.length, 960);
    expect(await stopped.future.timeout(const Duration(seconds: 3)), {'id': 71, 'token': token});
    expect(calls, ['pcmStart', 'pcmRead', 'pcmStop']);
  });

  group('BoundedAudioQueue (P0-3, P2-11)', () {
    test('healthy consumer draining >5s of audio experiences 0 false overflow gaps', () async {
      final queue = BoundedAudioQueue(
        maxDurationUs: 3000000, // 3s cap
        maxBytes: 256 * 1024,
      );
      const epoch = TranslationEpoch(sessionGeneration: 1);
      final received = <AudioEvent>[];
      final sub = queue.events.listen(received.add);

      // Offer 250 frames x 20ms = 5.0 seconds (> 3s budget) while consumer is active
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
        if (i % 10 == 0) {
          await Future<void>.delayed(Duration.zero);
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(queue.gapCount, 0);
      expect(queue.droppedFramesTotal, 0);
      expect(queue.bufferedBytes, 0);
      expect(received.whereType<AudioGap>(), isEmpty);
      expect(received.whereType<AudioFrameEvent>().length, 250);

      await sub.cancel();
      await queue.close();
    });

    test('paused consumer bounds memory strictly, coalesces real AudioGap, and delivers newest frames on resume', () async {
      final queue = BoundedAudioQueue(
        maxDurationUs: 100000, // 100 ms
        maxBytes: 256,
      );
      const epoch = TranslationEpoch(sessionGeneration: 1);
      final received = <AudioEvent>[];
      final sub = queue.events.listen(received.add);

      // Pause consumer -> delivery MUST stop and queue MUST bound backlog!
      sub.pause();
      for (var i = 0; i < 10; i++) {
        queue.tryOffer(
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
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(received, isEmpty);
      expect(queue.bufferedDurationUs, lessThanOrEqualTo(100000));
      expect(queue.bufferedBytes, lessThanOrEqualTo(256));
      expect(queue.length, 3); // frames 8, 9, 10 kept
      expect(queue.droppedFramesTotal, 7);

      // Diagnostic history stores only lightweight control events (0 AudioFrameEvent payloads)
      expect(queue.drainPendingEvents().whereType<AudioFrameEvent>(), isEmpty);

      // Resume -> coalesced AudioGap delivered first, followed by 3 newest frames
      sub.resume();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final gaps = received.whereType<AudioGap>().toList();
      final frames = received
          .whereType<AudioFrameEvent>()
          .map((e) => e.frame)
          .toList();
      expect(gaps.length, 1);
      expect(gaps.single.reason, 'queue_overflow');
      expect(gaps.single.droppedFrames, 7);
      expect(gaps.single.missedFromUs.us, 0);
      expect(gaps.single.missedToUs.us, 210000);
      expect(frames.map((f) => f.sequence).toList(), [8, 9, 10]);

      // clear() clears diagnostic history cleanly (P2-11)
      queue.offerGap(
        const AudioGap(
          epoch: epoch,
          missedFromUs: MediaTimeUs(0),
          missedToUs: MediaTimeUs(1000),
          reason: 'test',
        ),
      );
      queue.clear();
      expect(queue.drainPendingEvents(), isEmpty);

      await sub.cancel();
      await queue.close();
    });

    test('sync controller halts delivery immediately when consumer pauses mid-burst with 0 hidden async backlog (P0-3)', () async {
      final queue = BoundedAudioQueue(
        maxDurationUs: 60000, // 3 x 20ms frames max
        maxBytes: 192, // 3 x 64 bytes max
      );
      const epoch = TranslationEpoch(sessionGeneration: 1);
      final received = <AudioEvent>[];
      late StreamSubscription<AudioEvent> sub;
      sub = queue.events.listen((event) {
        received.add(event);
        if (event is AudioFrameEvent && event.frame.sequence == 1) {
          sub.pause();
        }
      });

      for (var i = 0; i < 10; i++) {
        queue.tryOffer(
          TimedAudioFrame(
            epoch: epoch,
            sequence: i + 1,
            mediaStartUs: MediaTimeUs(i * 20000),
            durationUs: 20000,
            format: AudioFormat.pcm16kMono,
            data: Uint8List(64),
          ),
        );
        if (i == 0) {
          queue.pumpNow();
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(received.length, 1);
      expect((received.single as AudioFrameEvent).frame.sequence, 1);
      expect(queue.bufferedBytes, lessThanOrEqualTo(192));
      expect(queue.bufferedDurationUs, lessThanOrEqualTo(60000));
      expect(queue.length, 3);

      sub.resume();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final gaps = received.whereType<AudioGap>().toList();
      final frames = received
          .whereType<AudioFrameEvent>()
          .map((e) => e.frame)
          .toList();
      expect(gaps.length, 1);
      expect(gaps.single.droppedFrames, 6);
      expect(frames.map((f) => f.sequence).toList(), [1, 8, 9, 10]);

      await sub.cancel();
      await queue.close();
    });

    test('drops single frame exceeding byte budget without blocking', () {
      final queue = BoundedAudioQueue(maxBytes: 128);
      final accepted = queue.tryOffer(
        TimedAudioFrame(
          epoch: const TranslationEpoch(),
          sequence: 1,
          mediaStartUs: const MediaTimeUs(1000),
          durationUs: 20000,
          format: AudioFormat.pcm16kMono,
          data: Uint8List(256),
        ),
      );
      expect(accepted, isFalse);
      expect(queue.length, 0);
      expect(queue.gapCount, 1);
      final gap = queue.drainPendingEvents().whereType<AudioGap>().single;
      expect(gap.reason, 'frame_exceeds_queue_budget');
    });
  });

  group('FlvAudioTagTap & FlvSplicerTapHost (P0-4, P1-7, P1-27, P1-28)', () {
    test('honestly advertises AAC without decoder, parses single-subscription FLV stream via FlvSplicerTapHost with 0 extra connections, and stops parsing on cancel', () async {
      final host = FlvSplicerTapHost();
      final tap = FlvAudioTagTap(wrapAacWithAdts: true, tapHost: host);

      expect(tap.upstreamConnectionCount, 0);
      expect(tap.capabilities.requiresZeroExtraUpstream, isTrue);
      // P0-4: without pcmDecoder, MUST NOT claim pcm16kMono support!
      expect(
        tap.capabilities.supportedFormats.every(
          (f) => f.encoding == AudioEncoding.aac,
        ),
        isTrue,
      );

      const epoch = TranslationEpoch(sessionGeneration: 2);
      final events = <AudioEvent>[];
      final sub = tap.open(const AudioRequest(epoch: epoch)).listen(events.add);
      expect(tap.isCapturing, isTrue);

      final aacSeqHeaderPayload = Uint8List.fromList([0xAF, 0x00, 0x11, 0x90]);
      final aacRaw1 = Uint8List.fromList([0xAF, 0x01, 0x21, 0x10, 0x04, 0x60]);
      final aacRaw2 = Uint8List.fromList([0xAF, 0x01, 0x22, 0x11, 0x05, 0x61]);
      final videoPayload = Uint8List.fromList([
        0x17,
        0x01,
        0x00,
        0x00,
        0x00,
        0xAA,
      ]);

      final flvBytes = _buildFlvStream(
        tags: [
          (type: 0x09, timestampMs: 0, payload: videoPayload),
          (type: 0x08, timestampMs: 0, payload: aacSeqHeaderPayload),
          (type: 0x08, timestampMs: 1000, payload: aacRaw1),
          (type: 0x08, timestampMs: 1021, payload: aacRaw2),
        ],
      );

      // Single-subscription playback stream passed through FlvSplicerTapHost (P1-27)
      final playbackUpstream = StreamController<List<int>>();
      final playbackReceived = <int>[];
      final playbackSub = host
          .tapPlaybackStream(playbackUpstream.stream)
          .listen(playbackReceived.addAll);

      for (var i = 0; i < flvBytes.length; i += 7) {
        final end = math.min<int>(flvBytes.length, i + 7);
        playbackUpstream.add(flvBytes.sublist(i, end));
      }
      await Future<void>.delayed(const Duration(milliseconds: 30));

      // Playback received 100% of bytes unchanged
      expect(playbackReceived, flvBytes);
      expect(tap.upstreamConnectionCount, 0);
      expect(tap.sampleRate, 48000);
      expect(tap.channels, 2);

      final frames = events
          .whereType<AudioFrameEvent>()
          .map((e) => e.frame)
          .toList();
      expect(frames.length, 2);
      expect(frames[0].format.encoding, AudioEncoding.aac);
      expect(frames[0].mediaStartUs.us, 1000000);
      expect(frames[1].mediaStartUs.us, 1021000);
      expect(frames[0].data[0], 0xFF);
      expect(frames[0].data[1], 0xF1);

      // P1-7: cancelling translation subscription immediately stops tap capture
      await sub.cancel();
      expect(tap.isCapturing, isFalse);
      expect(host.activeTapCount, 0);
      expect(
        tap.offerAudioTag(FlvAudioTag(timestampMs: 2000, payload: aacRaw1)),
        isFalse,
      );

      // Reusable reopen works cleanly after stopCapture
      final reopenedEvents = <AudioEvent>[];
      final sub2 = tap
          .open(
            const AudioRequest(epoch: TranslationEpoch(sessionGeneration: 3)),
          )
          .listen(reopenedEvents.add);
      expect(tap.isCapturing, isTrue);
      tap.offerAudioTag(FlvAudioTag(timestampMs: 3000, payload: aacRaw1));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(reopenedEvents.whereType<AudioFrameEvent>().length, 1);

      await sub2.cancel();
      await playbackSub.cancel();
      await playbackUpstream.close();
      host.close();
      await tap.close();
    });

    test('rejects unsupported FLV codecs (MP3 and 8-bit PCM) instead of mislabeling as AAC/S16LE (P1-28)', () async {
      final tap = FlvAudioTagTap();
      final events = <AudioEvent>[];
      final sub = tap
          .open(
            const AudioRequest(epoch: TranslationEpoch(sessionGeneration: 1)),
          )
          .listen(events.add);

      // MP3 (soundFormat = 2 -> 0x2F)
      expect(
        tap.offerAudioTag(
          FlvAudioTag(
            timestampMs: 100,
            payload: Uint8List.fromList([0x2F, 0xFF, 0xFB, 0x90, 0x00]),
          ),
        ),
        isFalse,
      );
      // 8-bit PCM LE (soundFormat = 3, soundSize = 0 -> 0x3C)
      expect(
        tap.offerAudioTag(
          FlvAudioTag(
            timestampMs: 200,
            payload: Uint8List.fromList([0x3C, 0x80, 0x81, 0x82, 0x83]),
          ),
        ),
        isFalse,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(tap.unsupportedCodecCount, 2);
      expect(events.whereType<AudioFrameEvent>(), isEmpty);
      expect(
        events.whereType<AudioGap>().any(
          (g) => g.reason.startsWith('unsupported_flv_audio_codec:'),
        ),
        isTrue,
      );

      await sub.cancel();
      await tap.close();
    });

    test('advertises and emits PCM16 only when a real pcmDecoder is configured (P0-4)', () async {
      final tap = FlvAudioTagTap(
        pcmDecoder: (encoded, inFmt, outFmt) => Uint8List(640),
        decodedPcmFormat: AudioFormat.pcm16kMono,
      );
      expect(tap.capabilities.supportsFormat(AudioFormat.pcm16kMono), isTrue);

      final events = <AudioEvent>[];
      final sub = tap
          .open(
            const AudioRequest(epoch: TranslationEpoch(sessionGeneration: 1)),
          )
          .listen(events.add);
      tap.offerAudioTag(
        FlvAudioTag(
          timestampMs: 0,
          payload: Uint8List.fromList([0xAF, 0x00, 0x11, 0x90]),
        ),
      );
      tap.offerAudioTag(
        FlvAudioTag(
          timestampMs: 500,
          payload: Uint8List.fromList([0xAF, 0x01, 0x21, 0x10]),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final frame = events.whereType<AudioFrameEvent>().single.frame;
      expect(frame.format, AudioFormat.pcm16kMono);
      expect(frame.data.length, 640);

      await sub.cancel();
      await tap.close();
    });

    test('isolates throwing pcmDecoder from playback stream (P1-22) and resynchronizes mid-stream after cancel (P1-23, P1-24)', () async {
      final host = FlvSplicerTapHost();
      final throwingTap = FlvAudioTagTap(
        tapHost: host,
        pcmDecoder: (_, __, ___) => throw StateError('decoder boom'),
      );
      final tapEvents = <AudioEvent>[];
      final tapSub = throwingTap
          .open(
            const AudioRequest(epoch: TranslationEpoch(sessionGeneration: 1)),
          )
          .listen(tapEvents.add);

      final aacTag = Uint8List.fromList([0xAF, 0x01, 0x21, 0x10, 0x04, 0x60]);
      final flv = _buildFlvStream(
        tags: [
          (
            type: 0x08,
            timestampMs: 0,
            payload: Uint8List.fromList([0xAF, 0x00, 0x11, 0x90]),
          ),
          (type: 0x08, timestampMs: 1000, payload: aacTag),
        ],
      );

      final upstream = StreamController<List<int>>();
      final playbackOut = <int>[];
      Object? playbackErr;
      final playbackSub = host
          .tapPlaybackStream(upstream.stream)
          .listen(playbackOut.addAll, onError: (Object e) => playbackErr = e);
      upstream.add(flv);
      await upstream.close();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(playbackErr, isNull);
      expect(playbackOut, flv);
      expect(
        tapEvents.whereType<AudioGap>().any(
          (g) => g.reason == 'flv_decoder_error',
        ),
        isTrue,
      );

      await tapSub.cancel();
      await playbackSub.cancel();
      host.close();
      await throwingTap.close();

      // Mid-stream cancel + reopen with mid-payload garbage resyncs cleanly
      final resyncTap = FlvAudioTagTap();
      final sub1 = resyncTap
          .open(
            const AudioRequest(epoch: TranslationEpoch(sessionGeneration: 1)),
          )
          .listen((_) {});
      await sub1.cancel();

      final resumedEvents = <AudioEvent>[];
      final sub2 = resyncTap
          .open(
            const AudioRequest(epoch: TranslationEpoch(sessionGeneration: 2)),
          )
          .listen(resumedEvents.add);

      final tagOnly = _buildFlvStream(
        tags: [(type: 0x08, timestampMs: 4200, payload: aacTag)],
      ).sublist(13);
      final midStreamChunk = Uint8List.fromList([
        0xDE,
        0xAD,
        0xBE,
        0xEF,
        0x01,
        0x02,
        0x03,
        0x04,
        0x05,
        0x06,
        0x07,
        0x08,
        0x09,
        ...tagOnly,
      ]);
      resyncTap.addFlvBytes(midStreamChunk);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final recovered = resumedEvents
          .whereType<AudioFrameEvent>()
          .map((e) => e.frame)
          .toList();
      expect(recovered.length, 1);
      expect(recovered.single.mediaStartUs.us, 4200000);
      expect(
        recovered.single.anchor!.monotonicTimeUs.us,
        lessThanOrEqualTo(TranslationClock.nowUs()),
      );

      await sub2.cancel();
      await resyncTap.close();
    });
  });

  group('HlsAudioSubscriber & MpegTsAudioDemuxer (P0-4, P1-7, P1-22, P1-23)', () {
    test('demuxes multi-packet MPEG-TS PES for >3s HLS segment into <=200ms ADTS units without wholesale drop', () async {
      // 200 ADTS frames @ 48kHz = ~4.26 seconds (> 3s queue budget!)
      final tsSegment = _buildMpegTsAudioSegment(adtsFrameCount: 200);
      final feed = HlsSegmentFeed(maxRetainedSegments: 8);
      feed.publish(
        HlsSegmentRecord(
          sequence: 10,
          bytes: tsSegment,
          mediaStartUs: const MediaTimeUs(0),
          durationUs: 4266666,
        ),
      );

      final subscriber = HlsAudioSubscriber(feed, initialSequence: 10);
      // P0-4: without decoder/extractor, MUST NOT claim PCM16
      expect(
        subscriber.capabilities.supportsFormat(AudioFormat.pcm16kMono),
        isFalse,
      );
      expect(
        subscriber.capabilities.supportedFormats.single.encoding,
        AudioEncoding.aac,
      );

      final events = <AudioEvent>[];
      final sub = subscriber
          .open(
            const AudioRequest(epoch: TranslationEpoch(sessionGeneration: 1)),
          )
          .listen(events.add);
      await Future<void>.delayed(const Duration(milliseconds: 40));

      // Playback cache untouched!
      expect(feed.retainedCount, 1);
      expect(feed.peekSequence(10)?.bytes.length, tsSegment.length);

      final frames = events
          .whereType<AudioFrameEvent>()
          .map((e) => e.frame)
          .toList();
      // ~4.26s split into <=200ms chunks -> ~22+ frames, ZERO dropped as oversized!
      expect(frames.length, greaterThanOrEqualTo(20));
      expect(frames.every((f) => f.durationUs <= 200000), isTrue);
      expect(
        frames.every((f) => f.format.encoding == AudioEncoding.aac),
        isTrue,
      );
      expect(
        events.whereType<AudioGap>().where(
          (g) => g.reason == 'frame_exceeds_queue_budget',
        ),
        isEmpty,
      );

      // P1-7: cancelling stops subscriber polling immediately
      await sub.cancel();
      expect(subscriber.isCapturing, isFalse);

      await subscriber.close();
      await feed.close();
    });

    test('streams 6s+ HLS segment to an async pausing consumer with 0 overflow drops and bounds stalled consumers (P1-1)', () async {
      // 300 ADTS frames @ 48kHz = 6.40s (>2x the 3s BoundedAudioQueue budget!)
      final longTs = _buildMpegTsAudioSegment(adtsFrameCount: 300);
      final feed = HlsSegmentFeed(maxRetainedSegments: 4);
      feed.publish(
        HlsSegmentRecord(
          sequence: 10,
          bytes: longTs,
          mediaStartUs: const MediaTimeUs(0),
          durationUs: 6400000,
        ),
      );

      final subscriber = HlsAudioSubscriber(feed, initialSequence: 10);
      final events = <AudioEvent>[];
      final done = Completer<void>();
      var inFlight = 0;

      late final StreamSubscription<AudioEvent> sub;
      sub = subscriber
          .open(
            const AudioRequest(epoch: TranslationEpoch(sessionGeneration: 1)),
          )
          .listen((event) {
            events.add(event);
            if (event is AudioFrameEvent) {
              // Mimic _SerialAudioSender pausing during async session.send()
              sub.pause();
              inFlight++;
              Future<void>.delayed(const Duration(milliseconds: 1), () {
                inFlight--;
                if (!done.isCompleted) {
                  sub.resume();
                }
              });
            }
          });

      // Wait until the entire 6.4s segment is consumed.
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (subscriber.consumedSegmentCount < 1 &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      // Drain final in-flight async send & queue tail.
      while ((inFlight > 0 || subscriber.queue.length > 0) &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      done.complete();

      final frames = events
          .whereType<AudioFrameEvent>()
          .map((e) => e.frame)
          .toList();
      final totalDurationUs = frames.fold<int>(
        0,
        (sum, f) => sum + f.durationUs,
      );
      expect(subscriber.consumedSegmentCount, 1);
      expect(subscriber.nextSequence, 11);
      expect(subscriber.queue.droppedFramesTotal, 0);
      expect(events.whereType<AudioGap>(), isEmpty);
      expect(frames.length, greaterThanOrEqualTo(30));
      expect(totalDurationUs, greaterThanOrEqualTo(6000000));

      await sub.cancel();
      await subscriber.close();
      await feed.close();

      // Permanently paused consumer still bounds memory and emits lapped gap when feed rolls over.
      final smallFeed = HlsSegmentFeed(maxRetainedSegments: 2);
      final stalledSub = HlsAudioSubscriber(smallFeed, initialSequence: 1);
      final stalledEvents = <AudioEvent>[];
      late final StreamSubscription<AudioEvent> sub2;
      sub2 = stalledSub
          .open(
            const AudioRequest(epoch: TranslationEpoch(sessionGeneration: 2)),
          )
          .listen((event) {
            stalledEvents.add(event);
            if (event is AudioFrameEvent) {
              sub2.pause();
            }
          });
      smallFeed.publish(
        HlsSegmentRecord(
          sequence: 1,
          bytes: longTs,
          mediaStartUs: const MediaTimeUs(0),
          durationUs: 6400000,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(stalledSub.queue.bufferedDurationUs, lessThanOrEqualTo(3000000));
      expect(stalledSub.queue.bufferedBytes, lessThanOrEqualTo(256 * 1024));

      // Roll feed past segment 1 (sequences 2 and 3 evict sequence 1).
      final shortTs = _buildMpegTsAudioSegment(adtsFrameCount: 20);
      smallFeed.publish(
        HlsSegmentRecord(
          sequence: 2,
          bytes: shortTs,
          mediaStartUs: const MediaTimeUs(6400000),
          durationUs: 426666,
        ),
      );
      smallFeed.publish(
        HlsSegmentRecord(
          sequence: 3,
          bytes: shortTs,
          mediaStartUs: const MediaTimeUs(6826666),
          durationUs: 426666,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(stalledSub.lappedGapCount, greaterThanOrEqualTo(1));

      await sub2.cancel();
      await stalledSub.close();
      await smallFeed.close();
    });

    test('delivers final HLS segment before close when feed.close() immediately follows publish() (P1-5)', () async {
      final tsSegment = _buildMpegTsAudioSegment(adtsFrameCount: 25);
      final feed = HlsSegmentFeed(maxRetainedSegments: 4);
      final subscriber = HlsAudioSubscriber(feed, initialSequence: 1);

      final events = <AudioEvent>[];
      final ended = Completer<void>();
      final sub = subscriber
          .open(
            const AudioRequest(epoch: TranslationEpoch(sessionGeneration: 1)),
          )
          .listen(
            events.add,
            onDone: () {
              if (!ended.isCompleted) ended.complete();
            },
          );

      // Immediately publish the final segment and close the feed back-to-back.
      feed.publish(
        HlsSegmentRecord(
          sequence: 1,
          bytes: tsSegment,
          mediaStartUs: const MediaTimeUs(0),
          durationUs: 533333,
        ),
      );
      await feed.close();
      await ended.future.timeout(const Duration(seconds: 2));

      final frames = events
          .whereType<AudioFrameEvent>()
          .map((e) => e.frame)
          .toList();
      expect(subscriber.consumedSegmentCount, 1);
      expect(frames, isNotEmpty);
      expect(events.whereType<AudioSourceEnded>(), isNotEmpty);

      await sub.cancel();
      await subscriber.close();
    });

    test('retains queued tail frames across HLS EOF while paused and delivers them on resume before AudioSourceEnded (P1-5)', () async {
      // 100 ADTS frames @ 48kHz = ~2.13s (fits completely in 3s BoundedAudioQueue!)
      final tsSegment = _buildMpegTsAudioSegment(adtsFrameCount: 100);
      final feed = HlsSegmentFeed(maxRetainedSegments: 4);
      final subscriber = HlsAudioSubscriber(feed, initialSequence: 1);

      final events = <AudioEvent>[];
      final ended = Completer<void>();
      late final StreamSubscription<AudioEvent> sub;
      sub = subscriber
          .open(
            const AudioRequest(epoch: TranslationEpoch(sessionGeneration: 1)),
          )
          .listen(
            (event) {
              events.add(event);
              if (event is AudioFrameEvent &&
                  events.whereType<AudioFrameEvent>().length == 1) {
                // Pause right after first frame so remaining frames sit in `_queue._frames`.
                sub.pause();
              }
            },
            onDone: () {
              if (!ended.isCompleted) ended.complete();
            },
          );

      feed.publish(
        HlsSegmentRecord(
          sequence: 1,
          bytes: tsSegment,
          mediaStartUs: const MediaTimeUs(0),
          durationUs: 2133333,
        ),
      );
      await feed.close();
      await Future<void>.delayed(const Duration(milliseconds: 15));

      // Still paused: tail frames MUST remain buffered and EOF MUST NOT have fired early!
      expect(events.whereType<AudioFrameEvent>().length, 1);
      expect(subscriber.queue.length, greaterThanOrEqualTo(9));
      expect(ended.isCompleted, isFalse);

      // Resume: ALL remaining tail frames drain first, followed by AudioSourceEnded.
      sub.resume();
      await ended.future.timeout(const Duration(seconds: 2));

      final frames = events
          .whereType<AudioFrameEvent>()
          .map((e) => e.frame)
          .toList();
      expect(frames.length, greaterThanOrEqualTo(10));
      expect(events.last, isA<AudioSourceEnded>());

      await sub.cancel();
      await subscriber.close();
    });

    test('seekEpoch change after partial emission of latestSequence delivers ONLY undelivered suffix with 0 prefix replay and 0 suffix loss (P1-6)', () async {
      // 300 ADTS frames = 6.4s -> pauses right after Frame #0 while segment 20 is still latestSequence!
      final longTs = _buildMpegTsAudioSegment(adtsFrameCount: 300);
      final expectedUnits = HlsAudioSubscriber.demuxHlsSegment(longTs).units;
      final feed = HlsSegmentFeed(maxRetainedSegments: 4);
      final subscriber = HlsAudioSubscriber(feed, initialSequence: 20);

      final events = <AudioEvent>[];
      const baseEpoch = TranslationEpoch(sessionGeneration: 1);
      var pauseOnFirstOnly = true;
      late final StreamSubscription<AudioEvent> sub;
      sub = subscriber.open(const AudioRequest(epoch: baseEpoch)).listen((
        event,
      ) {
        events.add(event);
        if (event is AudioFrameEvent && pauseOnFirstOnly) {
          pauseOnFirstOnly = false;
          sub.pause();
        }
      });

      feed.publish(
        HlsSegmentRecord(
          sequence: 20,
          bytes: longTs,
          mediaStartUs: const MediaTimeUs(0),
          durationUs: 6400000,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 15));

      // Frame #0 of segment 20 was delivered; remaining suffix frames are still pending.
      final prefixFrames = events
          .whereType<AudioFrameEvent>()
          .map((e) => e.frame)
          .toList();
      expect(prefixFrames.length, 1);
      final firstStartUs = prefixFrames.single.mediaStartUs.us;
      expect(subscriber.nextSequence, 20);
      expect(feed.latestSequence, 20);

      // Live-edge seekEpoch change resumes segment 20, filters out already-delivered Frame #0,
      // and delivers EVERY remaining suffix frame under seekEpoch: 1!
      subscriber.updateEpoch(
        const TranslationEpoch(sessionGeneration: 1, seekEpoch: 1),
      );
      expect(subscriber.nextSequence, 20);

      sub.resume();
      subscriber.pollAvailable();
      await Future<void>.delayed(const Duration(milliseconds: 25));

      final allSeg20Frames = events
          .whereType<AudioFrameEvent>()
          .map((e) => e.frame)
          .toList();
      // Exact total count: 0 prefix frames replayed AND 0 suffix frames lost!
      expect(allSeg20Frames.length, expectedUnits.length);
      // Strictly increasing mediaStartUs across prefix + suffix (Frame #0 never replayed).
      for (var i = 1; i < allSeg20Frames.length; i++) {
        expect(
          allSeg20Frames[i].mediaStartUs.us,
          greaterThan(allSeg20Frames[i - 1].mediaStartUs.us),
        );
        expect(allSeg20Frames[i].mediaStartUs.us, greaterThan(firstStartUs));
        expect(allSeg20Frames[i].epoch.seekEpoch, 1);
      }
      expect(subscriber.nextSequence, 21);

      // After segment 20 finishes completely, another seekEpoch MUST advance to 21 with 0 replay!
      subscriber.updateEpoch(
        const TranslationEpoch(sessionGeneration: 1, seekEpoch: 2),
      );
      expect(subscriber.nextSequence, 21);
      subscriber.pollAvailable();
      await Future<void>.delayed(const Duration(milliseconds: 15));
      expect(events.whereType<AudioFrameEvent>().length, expectedUnits.length);

      await sub.cancel();
      await subscriber.close();
      await feed.close();
    });

    test('seekEpoch re-demux with variable-length pcmDecoder keeps deterministic mediaStartUs without watermark drift (P1-6)', () async {
      // 30 ADTS frames (~640ms) -> multiple <=200ms units
      final tsSegment = _buildMpegTsAudioSegment(adtsFrameCount: 30);
      final expectedUnits = HlsAudioSubscriber.demuxHlsSegment(tsSegment).units;
      expect(expectedUnits.length, greaterThanOrEqualTo(3));

      final feed = HlsSegmentFeed(maxRetainedSegments: 4);
      var decodePass = 0;
      var unitInPass = 0;
      final subscriber = HlsAudioSubscriber(
        feed,
        initialSequence: 42,
        pcmDecoder: (payload, inputFmt, outputFmt) {
          final idx = unitInPass++;
          // Pass 0: return inflated PCM length for unit 0;
          // Pass 1 (after seekEpoch): return null for unit 0 and normal PCM for remaining units!
          if (decodePass == 0 && idx == 0) {
            return Uint8List(12800); // 400ms @ 16kHz mono S16LE
          }
          if (decodePass == 1 && idx == 0) {
            return null;
          }
          return Uint8List(3200); // 100ms
        },
      );

      final events = <AudioEvent>[];
      var pauseAfterFirst = true;
      late final StreamSubscription<AudioEvent> sub;
      sub = subscriber
          .open(
            const AudioRequest(epoch: TranslationEpoch(sessionGeneration: 1)),
          )
          .listen((event) {
            events.add(event);
            if (event is AudioFrameEvent && pauseAfterFirst) {
              pauseAfterFirst = false;
              sub.pause();
            }
          });

      feed.publish(
        HlsSegmentRecord(
          sequence: 42,
          bytes: tsSegment,
          mediaStartUs: const MediaTimeUs(0),
          durationUs: 640000,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 15));
      expect(events.whereType<AudioFrameEvent>().length, 1);

      // Switch to pass 1 (unit 0 now decodes to null), trigger seekEpoch, and resume!
      decodePass = 1;
      unitInPass = 0;
      subscriber.updateEpoch(
        const TranslationEpoch(sessionGeneration: 1, seekEpoch: 1),
      );
      sub.resume();
      subscriber.pollAvailable();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final delivered = events
          .whereType<AudioFrameEvent>()
          .map((e) => e.frame)
          .toList();
      // Exact total units delivered across pass 0 (unit 0) + pass 1 (units 1..N-1)!
      expect(delivered.length, expectedUnits.length);
      for (var i = 1; i < delivered.length; i++) {
        expect(
          delivered[i].mediaStartUs.us,
          greaterThan(delivered[i - 1].mediaStartUs.us),
        );
        expect(delivered[i].epoch.seekEpoch, 1);
      }

      await sub.cancel();
      await subscriber.close();
      await feed.close();
    });

    test('seekEpoch change does NOT skip latestSequence when frames were only queued while paused and never delivered (P1-6)', () async {
      final tsSegment = _buildMpegTsAudioSegment(adtsFrameCount: 25);
      final feed = HlsSegmentFeed(maxRetainedSegments: 4);
      final subscriber = HlsAudioSubscriber(feed, initialSequence: 30);

      final events = <AudioEvent>[];
      final sub = subscriber
          .open(
            const AudioRequest(epoch: TranslationEpoch(sessionGeneration: 1)),
          )
          .listen(events.add);
      // Pause BEFORE segment 30 arrives: frames enter `_queue` but 0 frames are delivered!
      sub.pause();

      feed.publish(
        HlsSegmentRecord(
          sequence: 30,
          bytes: tsSegment,
          mediaStartUs: const MediaTimeUs(0),
          durationUs: 533333,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 15));
      expect(events.whereType<AudioFrameEvent>(), isEmpty);
      expect(subscriber.queue.length, greaterThan(0));

      // seekEpoch change clears queued-but-undelivered frames and MUST still start at 30!
      subscriber.updateEpoch(
        const TranslationEpoch(sessionGeneration: 1, seekEpoch: 1),
      );
      expect(subscriber.nextSequence, 30);

      sub.resume();
      subscriber.pollAvailable();
      await Future<void>.delayed(const Duration(milliseconds: 15));
      final delivered = events
          .whereType<AudioFrameEvent>()
          .map((e) => e.frame)
          .toList();
      expect(delivered, isNotEmpty);
      expect(delivered.first.epoch.seekEpoch, 1);

      await sub.cancel();
      await subscriber.close();
      await feed.close();
    });

    test('seekEpoch live-edge jump positions cursor at max(nextSequence, latestSequence) without replaying billed segments (P1-6)', () async {
      final tsSegment = _buildMpegTsAudioSegment(adtsFrameCount: 20);
      final feed = HlsSegmentFeed(maxRetainedSegments: 8);
      final subscriber = HlsAudioSubscriber(feed, initialSequence: 10);

      final events = <AudioEvent>[];
      const initialEpoch = TranslationEpoch(sessionGeneration: 1);
      final sub = subscriber
          .open(const AudioRequest(epoch: initialEpoch))
          .listen(events.add);

      // Publish and consume segments 10, 11, 12.
      for (var seq = 10; seq <= 12; seq++) {
        feed.publish(
          HlsSegmentRecord(
            sequence: seq,
            bytes: tsSegment,
            mediaStartUs: MediaTimeUs((seq - 10) * 426666),
            durationUs: 426666,
          ),
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(subscriber.consumedSegmentCount, 3);
      expect(subscriber.nextSequence, 13);
      final countBeforeSeek = events.whereType<AudioFrameEvent>().length;
      expect(countBeforeSeek, greaterThan(0));

      // 1. Live-edge seekEpoch change when already caught up: MUST NOT replay 10/11/12!
      subscriber.updateEpoch(
        const TranslationEpoch(sessionGeneration: 1, seekEpoch: 1),
      );
      expect(subscriber.nextSequence, 13);
      subscriber.pollAvailable();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(events.whereType<AudioFrameEvent>().length, countBeforeSeek);
      expect(subscriber.consumedSegmentCount, 3);

      // 2. New live segment 13 arrives -> consumed cleanly with new seekEpoch.
      feed.publish(
        HlsSegmentRecord(
          sequence: 13,
          bytes: tsSegment,
          mediaStartUs: const MediaTimeUs(3 * 426666),
          durationUs: 426666,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(subscriber.consumedSegmentCount, 4);
      expect(subscriber.nextSequence, 14);
      final framesAfter13 = events
          .whereType<AudioFrameEvent>()
          .map((e) => e.frame)
          .toList();
      expect(framesAfter13.length, greaterThan(countBeforeSeek));
      expect(framesAfter13.last.epoch.seekEpoch, 1);

      // 3. When lagging behind live edge (segments 14, 15, 16 buffered while paused),
      // seekEpoch jump skips stale 14/15 and lands directly on live edge 16!
      sub.pause();
      subscriber.stopCapture();
      for (var seq = 14; seq <= 16; seq++) {
        feed.publish(
          HlsSegmentRecord(
            sequence: seq,
            bytes: tsSegment,
            mediaStartUs: MediaTimeUs((seq - 10) * 426666),
            durationUs: 426666,
          ),
        );
      }
      subscriber.updateEpoch(
        const TranslationEpoch(sessionGeneration: 1, seekEpoch: 2),
      );
      expect(subscriber.nextSequence, 16);

      await sub.cancel();
      await subscriber.close();
      await feed.close();
    });

    test('explicitly rejects unsupported fMP4 containers instead of emitting container bytes as audio (P1-22)', () async {
      final fmp4 = Uint8List.fromList([
        0x00, 0x00, 0x00, 0x18,
        0x66, 0x74, 0x79, 0x70, // 'ftyp'
        0x69, 0x73, 0x6F, 0x6D,
      ]);
      final feed = HlsSegmentFeed(maxRetainedSegments: 4);
      feed.publish(
        HlsSegmentRecord(
          sequence: 1,
          bytes: fmp4,
          mediaStartUs: const MediaTimeUs(0),
          durationUs: 2000000,
        ),
      );

      final subscriber = HlsAudioSubscriber(feed, initialSequence: 1);
      final events = <AudioEvent>[];
      final sub = subscriber
          .open(
            const AudioRequest(epoch: TranslationEpoch(sessionGeneration: 1)),
          )
          .listen(events.add);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(subscriber.unsupportedSegmentCount, 1);
      expect(events.whereType<AudioFrameEvent>(), isEmpty);
      expect(
        events.whereType<AudioGap>().any(
          (g) => g.reason == 'unsupported_hls_container:fmp4',
        ),
        isTrue,
      );

      await sub.cancel();
      await subscriber.close();
      await feed.close();
    });
  });

  group('TimedPcmBridge & LocalMediaAudioSource (P1-29..31, P1-34, P2-10)', () {
    test('replays initial TimelineAnchor on listen, preserves seek position on reopen, flushes remaining PCM on graceful EOF, and validates runtime args', () async {
      // P2-10: runtime validation rejects zero channels / sampleRate / compressed encoding
      expect(
        () => TimedPcmBridge(
          epoch: const TranslationEpoch(),
          initialAnchor: const TimelineAnchor(
            epoch: TranslationEpoch(),
            sourceTimeUs: SourceTimeUs(0),
            mediaTimeUs: MediaTimeUs(0),
            monotonicTimeUs: MonotonicTimeUs(0),
          ),
          format: const AudioFormat(
            encoding: AudioEncoding.pcmS16le,
            sampleRate: 16000,
            channels: 0,
          ),
        ),
        throwsArgumentError,
      );

      // P1-29 + P1-31 + P1-34: seek position preserved, initial anchor delivered on listen, graceful EOF flushes remainder
      var fakeMonoUs = 100000;
      final source = LocalMediaAudioSource(
        monotonicClockUs: () => fakeMonoUs += 1000,
      );
      source.setMediaPosition(const MediaTimeUs(12500000)); // 12.5s seek pos

      final events = <AudioEvent>[];
      final sub = source
          .open(
            const AudioRequest(
              epoch: TranslationEpoch(sessionGeneration: 1, seekEpoch: 2),
            ),
          )
          .listen(events.add);

      // Push 1 full frame (640 bytes = 20ms) + 320 bytes trailing partial (10ms)
      expect(source.pushPcm(Uint8List(960)), 1);
      await source.finishInput();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // First event MUST be initial TimelineAnchor at 12.5s (not lost before subscribe!)
      expect(events.first, isA<AudioAnchorEvent>());
      final anchor = (events.first as AudioAnchorEvent).anchor;
      expect(anchor.mediaTimeUs.us, 12500000);
      // Shared monotonic clock uses Stopwatch-scale (not wall-clock ~1.7e15)
      expect(anchor.monotonicTimeUs.us, lessThan(1000000000));

      final frames = events
          .whereType<AudioFrameEvent>()
          .map((e) => e.frame)
          .toList();
      expect(frames.length, 2); // full 20ms frame + flushed 10ms trailing frame
      expect(frames[0].mediaStartUs.us, 12500000);
      expect(frames[1].mediaStartUs.us, 12520000);
      expect(frames[1].durationUs, 10000);

      await sub.cancel();
    });
  });

  group('ZeroBloatLocalVad (P1-40)', () {
    test(
      'rejects compressed AAC frames and resets cleanly on gap/epoch change',
      () {
        final vad = ZeroBloatLocalVad(level: SilenceGateLevel.standard);

        // Compressed AAC frame MUST throw ArgumentError instead of fabricating RMS=1.0
        expect(
          () => vad.processFrame(
            TimedAudioFrame(
              epoch: const TranslationEpoch(),
              sequence: 1,
              mediaStartUs: const MediaTimeUs(0),
              durationUs: 21333,
              format: const AudioFormat(
                encoding: AudioEncoding.aac,
                sampleRate: 48000,
                channels: 2,
              ),
              data: Uint8List.fromList([0xFF, 0xF1, 0x4C, 0x80]),
            ),
          ),
          throwsArgumentError,
        );

        // Voiced PCM16 enters speech state
        final voiced = _generateSinePcm16(
          sampleRate: 16000,
          durationMs: 20,
          frequencyHz: 500,
          amplitude: 0.35,
        );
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

        // onGap resets speech state immediately
        vad.onGap(
          const AudioGap(
            epoch: TranslationEpoch(sessionGeneration: 1),
            missedFromUs: MediaTimeUs(60000),
            missedToUs: MediaTimeUs(200000),
            reason: 'queue_overflow',
          ),
        );
        expect(vad.isInSpeech, isFalse);
      },
    );
  });

  group('VodSubtitleTrackBridge (P1-38, P2-16)', () {
    test(
      'updates subtitle epoch cleanly and returns empty streams after close',
      () async {
        final bridge = VodSubtitleTrackBridge();
        bridge.registerTrack(
          const SubtitleTrackInfo(
            id: 'vod-ja',
            language: 'ja',
            title: '日本語',
            codec: 'srt',
            isExternal: true,
          ),
          const [
            SubtitleCueEvent(
              trackId: 'vod-ja',
              text: 'テスト字幕',
              startUs: MediaTimeUs(1000000),
              endUs: MediaTimeUs(3000000),
            ),
          ],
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

        // P2-16: closed bridge returns empty streams without throwing
        expect(await bridge.subtitleCues.toList(), isEmpty);
        expect(await bridge.subtitleTracks.toList(), isEmpty);
      },
    );
  });
}
