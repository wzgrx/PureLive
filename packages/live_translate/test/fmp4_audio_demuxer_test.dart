import 'dart:typed_data';

import 'package:live_translate/live_translate.dart';
import 'package:test/test.dart';

Uint8List _box(String type, List<int> payload) {
  final total = 8 + payload.length;
  final out = Uint8List(total);
  ByteData.sublistView(out).setUint32(0, total);
  for (var i = 0; i < 4; i++) {
    out[4 + i] = type.codeUnitAt(i);
  }
  out.setRange(8, total, payload);
  return out;
}

Uint8List _concat(List<List<int>> parts) {
  final b = BytesBuilder(copy: false);
  parts.forEach(b.add);
  return b.takeBytes();
}

/// Builds a synthetic CMAF fMP4 init segment mirroring Twitch Enhanced Broadcasting (`ftyp` + `moov`).
Uint8List _buildCmafInitSegment({int audioTrackId = 1, int videoTrackId = 2}) {
  final ftyp = _box('ftyp', [
    ...'iso5'.codeUnits,
    0, 0, 2, 0, // minor_version
    ...'iso6mp41'.codeUnits,
  ]);

  // tkhd v0 (84 bytes payload -> 92 bytes box)
  final audioTkhdPayload = Uint8List(84);
  ByteData.sublistView(audioTkhdPayload).setUint32(12, audioTrackId);
  final audioTkhd = _box('tkhd', audioTkhdPayload);

  // mdhd v0 (24 bytes payload -> 32 bytes box) with timescale 48000
  final audioMdhdPayload = Uint8List(24);
  ByteData.sublistView(audioMdhdPayload).setUint32(12, 48000);
  final audioMdhd = _box('mdhd', audioMdhdPayload);

  // hdlr 'soun'
  final audioHdlr = _box('hdlr', [
    0, 0, 0, 0, // version/flags
    0, 0, 0, 0, // pre_defined
    ...'soun'.codeUnits,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, // reserved
    ...'SoundHandler\x00'.codeUnits,
  ]);

  // esds with ASC = [0x11, 0x90] (AAC-LC, 48kHz, 2ch)
  final esds = _box('esds', [
    0x00, 0x00, 0x00, 0x00, // FullBox version/flags
    0x03, 0x80, 0x80, 0x80, 0x22, 0x00, 0x01, 0x00,
    0x04, 0x80, 0x80, 0x80, 0x14, 0x40, 0x15, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x05, 0x80, 0x80, 0x80, 0x02, 0x11, 0x90,
    0x06, 0x80, 0x80, 0x80, 0x01, 0x02,
  ]);

  final mp4aHeader = Uint8List(28);
  ByteData.sublistView(mp4aHeader)
    ..setUint16(6, 1) // data_reference_index
    ..setUint16(16, 2) // channelcount
    ..setUint16(18, 16) // samplesize
    ..setUint16(24, 48000); // samplerate (16.16 integer)
  final mp4a = _box('mp4a', _concat([mp4aHeader, esds]));
  final stsd = _box(
    'stsd',
    _concat([
      [0, 0, 0, 0, 0, 0, 0, 1],
      mp4a,
    ]),
  );
  final stbl = _box('stbl', stsd);
  final minf = _box('minf', stbl);
  final audioMdia = _box('mdia', _concat([audioMdhd, audioHdlr, minf]));
  final audioTrak = _box('trak', _concat([audioTkhd, audioMdia]));

  // Video track (ignored by audio demuxer)
  final videoTkhdPayload = Uint8List(84);
  ByteData.sublistView(videoTkhdPayload).setUint32(12, videoTrackId);
  final videoHdlr = _box('hdlr', [0, 0, 0, 0, 0, 0, 0, 0, ...'vide'.codeUnits, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]);
  final videoTrak = _box('trak', _concat([_box('tkhd', videoTkhdPayload), _box('mdia', videoHdlr)]));

  // mvex -> trex for audio track (default duration 1024)
  final trexPayload = Uint8List(24);
  ByteData.sublistView(trexPayload)
    ..setUint32(4, audioTrackId)
    ..setUint32(8, 1)
    ..setUint32(12, 1024)
    ..setUint32(16, 0);
  final mvex = _box('mvex', _box('trex', trexPayload));

  final moov = _box('moov', _concat([audioTrak, videoTrak, mvex]));
  return _concat([ftyp, moov]);
}

/// Builds a synthetic CMAF media segment with leading `emsg` + 2 `moof`/`mdat` chunks.
Uint8List _buildCmafMediaSegment({int audioTrackId = 1, int videoTrackId = 2}) {
  final emsg = _box('emsg', [0, 0, 0, 0, ...'urn:twitch:id3\x00'.codeUnits, 0, 0, 0, 0]);

  Uint8List makeChunk({
    required int baseDecodeTime,
    required List<Uint8List> audioSamples,
    required Uint8List videoBytes,
  }) {
    // Build tfhd + tfdt + trun for audio and video.
    final audioTfhdPayload = Uint8List(8);
    ByteData.sublistView(audioTfhdPayload)
      ..setUint32(0, 0x020000) // default_base_is_moof
      ..setUint32(4, audioTrackId);
    final audioTfhd = _box('tfhd', audioTfhdPayload);

    final audioTfdtPayload = Uint8List(8);
    ByteData.sublistView(audioTfdtPayload).setUint32(4, baseDecodeTime);
    final audioTfdt = _box('tfdt', audioTfdtPayload);

    // Placeholder audio trun (flags = 0x000201: data_offset + sample_size)
    Uint8List buildAudioTrun(int dataOffset) {
      final p = Uint8List(12 + audioSamples.length * 4);
      final bd = ByteData.sublistView(p)
        ..setUint32(0, 0x000201)
        ..setUint32(4, audioSamples.length)
        ..setInt32(8, dataOffset);
      for (var i = 0; i < audioSamples.length; i++) {
        bd.setUint32(12 + i * 4, audioSamples[i].length);
      }
      return _box('trun', p);
    }

    final videoTfhdPayload = Uint8List(8);
    ByteData.sublistView(videoTfhdPayload)
      ..setUint32(0, 0x020000)
      ..setUint32(4, videoTrackId);
    final videoTrunPayload = Uint8List(16);
    ByteData.sublistView(videoTrunPayload)
      ..setUint32(0, 0x000201)
      ..setUint32(4, 1)
      ..setInt32(8, 0)
      ..setUint32(12, videoBytes.length);
    final videoTraf = _box('traf', _concat([_box('tfhd', videoTfhdPayload), _box('trun', videoTrunPayload)]));

    final mfhd = _box('mfhd', [0, 0, 0, 0, 0, 0, 0, 1]);
    // Measure moof size with dummy data_offset=0, then set data_offset = moofLen + 8 (mdat header).
    final dummyAudioTraf = _box('traf', _concat([audioTfhd, audioTfdt, buildAudioTrun(0)]));
    final dummyMoof = _box('moof', _concat([mfhd, dummyAudioTraf, videoTraf]));
    final audioOffsetFromMoof = dummyMoof.length + 8;

    final audioTraf = _box('traf', _concat([audioTfhd, audioTfdt, buildAudioTrun(audioOffsetFromMoof)]));
    final moof = _box('moof', _concat([mfhd, audioTraf, videoTraf]));
    final mdat = _box('mdat', _concat([...audioSamples, videoBytes]));
    return _concat([moof, mdat]);
  }

  final chunk1 = makeChunk(
    baseDecodeTime: 0,
    audioSamples: [
      Uint8List.fromList([0x21, 0x10, 0x04, 0x60, 0x8C, 0x1C]),
      Uint8List.fromList([0x21, 0x10, 0x05, 0x60, 0x8C, 0x1D]),
    ],
    videoBytes: Uint8List.fromList([0x00, 0x00, 0x00, 0x02, 0x65, 0x88]),
  );
  final chunk2 = makeChunk(
    baseDecodeTime: 2048,
    audioSamples: [
      Uint8List.fromList([0x21, 0x10, 0x06, 0x60, 0x8C, 0x1E]),
    ],
    videoBytes: Uint8List.fromList([0x00, 0x00, 0x00, 0x02, 0x41, 0x9A]),
  );

  return _concat([emsg, chunk1, chunk2]);
}

void main() {
  group('Fmp4AudioDemuxer + HlsAudioSubscriber CMAF fMP4 support', () {
    test('parses Twitch-style CMAF init segment and demuxes emsg + multi-moof/mdat into valid ADTS frames', () {
      final init = _buildCmafInitSegment();
      final media = _buildCmafMediaSegment();

      expect(Fmp4AudioDemuxer.looksLikeFmp4(init), isTrue);
      expect(Fmp4AudioDemuxer.hasMoovBox(init), isTrue);
      expect(Fmp4AudioDemuxer.looksLikeFmp4(media), isTrue);
      expect(Fmp4AudioDemuxer.hasMoofBox(media), isTrue);

      final track = Fmp4AudioDemuxer.parseInitSegment(init);
      expect(track, isNotNull);
      expect(track!.trackId, 1);
      expect(track.timescale, 48000);
      expect(track.sampleRate, 48000);
      expect(track.channels, 2);
      expect(track.audioObjectType, 2);
      expect(track.audioSpecificConfig, Uint8List.fromList([0x11, 0x90]));

      final res = const Fmp4AudioDemuxer().demuxMediaSegment(media, track: track);
      expect(res.supported, isTrue);
      expect(res.units, isNotEmpty);
      // 3 AAC samples × (7-byte ADTS header + 6-byte raw AU) = 39 bytes total.
      final totalBytes = res.units.fold<int>(0, (s, u) => s + u.data.length);
      expect(totalBytes, 39);
      // Verify ADTS sync word on first frame.
      expect(res.units.first.data[0], 0xFF);
      expect(res.units.first.data[1] & 0xF0, 0xF0);
      expect(res.units.first.ptsUs, 0);
      expect(res.units.first.audioSpecificConfig, Uint8List.fromList([0x11, 0x90]));
    });

    test('HlsAudioSubscriber demuxes CMAF init + media segments and retains init across ring eviction', () async {
      final init = _buildCmafInitSegment();
      final media = _buildCmafMediaSegment();
      final feed = HlsSegmentFeed(maxRetainedSegments: 2);

      // Publish init segment, then 3 media segments so init is evicted from the 2-slot ring!
      expect(
        feed.publish(
          HlsSegmentRecord(
            sequence: 1,
            bytes: init,
            mediaStartUs: const MediaTimeUs(0),
            durationUs: 0,
            isInitSegment: true,
          ),
        ),
        isTrue,
      );
      expect(feed.latestInitSegment, isNotNull);
      for (var seq = 2; seq <= 4; seq++) {
        feed.publish(
          HlsSegmentRecord(
            sequence: seq,
            bytes: media,
            mediaStartUs: MediaTimeUs((seq - 2) * 2000000),
            durationUs: 2000000,
          ),
        );
      }
      // Init segment (seq 1) was evicted from ring, yet feed.latestInitSegment still retains it!
      expect(feed.earliestSequence, 3);

      final sub = HlsAudioSubscriber(feed, evictConsumedSegments: true);
      final events = <AudioEvent>[];
      final listen = sub.open(const AudioRequest(epoch: TranslationEpoch())).listen(events.add);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      final frames = events.whereType<AudioFrameEvent>().map((e) => e.frame).toList();
      expect(frames, isNotEmpty);
      expect(sub.unsupportedSegmentCount, 0);
      expect(frames.first.format, const AudioFormat(encoding: AudioEncoding.aac, sampleRate: 48000, channels: 2));
      expect(frames.first.audioSpecificConfig, Uint8List.fromList([0x11, 0x90]));

      await listen.cancel();
      await sub.close();
      await feed.close();
    });

    test('handles epoch-scale 64-bit tfdt without integer overflow and A->B->A init switch', () async {
      // Simulate year-2026 epoch tfdt (~1.798e9 s * 48000 = 8.63e13 ticks -> would overflow 64-bit * 1e6!).
      const epochTfdt = 86321424000000;
      final initA = _buildCmafInitSegment();
      final initB = _buildCmafInitSegment(audioTrackId: 3, videoTrackId: 4);

      Uint8List buildEpochMedia(int trackId) {
        final tfhd = Uint8List(8);
        ByteData.sublistView(tfhd)
          ..setUint32(0, 0x020000)
          ..setUint32(4, trackId);
        final tfdt = Uint8List(12);
        ByteData.sublistView(tfdt)
          ..setUint8(0, 1) // version 1 = 64-bit baseMediaDecodeTime
          ..setUint64(4, epochTfdt);
        final sample = Uint8List.fromList([0x21, 0x10, 0x04, 0x60, 0x8C, 0x1C]);
        Uint8List makeTrun(int offset) {
          final p = Uint8List(16);
          ByteData.sublistView(p)
            ..setUint32(0, 0x000201)
            ..setUint32(4, 1)
            ..setInt32(8, offset)
            ..setUint32(12, sample.length);
          return _box('trun', p);
        }

        final mfhd = _box('mfhd', [0, 0, 0, 0, 0, 0, 0, 1]);
        final dummyMoof = _box(
          'moof',
          _concat([
            mfhd,
            _box('traf', _concat([_box('tfhd', tfhd), _box('tfdt', tfdt), makeTrun(0)])),
          ]),
        );
        final moof = _box(
          'moof',
          _concat([
            mfhd,
            _box('traf', _concat([_box('tfhd', tfhd), _box('tfdt', tfdt), makeTrun(dummyMoof.length + 8)])),
          ]),
        );
        return _concat([moof, _box('mdat', sample)]);
      }

      final trackA = Fmp4AudioDemuxer.parseInitSegment(initA)!;
      final epochRes = const Fmp4AudioDemuxer().demuxMediaSegment(buildEpochMedia(1), track: trackA);
      expect(epochRes.supported, isTrue);
      expect(epochRes.units, hasLength(1));
      expect(epochRes.units.single.ptsUs, 1798363000000000); // exact, positive, zero overflow!

      // Test A -> B -> A init switch with ring eviction across B -> A!
      final feed = HlsSegmentFeed(maxRetainedSegments: 2);
      final sub = HlsAudioSubscriber(feed, evictConsumedSegments: true);
      final frames = <TimedAudioFrame>[];
      final listen = sub.open(const AudioRequest(epoch: TranslationEpoch())).listen((ev) {
        if (ev is AudioFrameEvent) frames.add(ev.frame);
      });

      feed
        ..publish(
          HlsSegmentRecord(
            sequence: 1,
            bytes: initA,
            mediaStartUs: const MediaTimeUs(0),
            durationUs: 0,
            isInitSegment: true,
          ),
        )
        ..publish(
          HlsSegmentRecord(
            sequence: 2,
            bytes: buildEpochMedia(1),
            mediaStartUs: const MediaTimeUs(0),
            durationUs: 2000000,
          ),
        );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(frames, hasLength(1));

      // Switch to track 3 (ad break) then back to track 1 (main stream).
      feed
        ..publish(
          HlsSegmentRecord(
            sequence: 3,
            bytes: initB,
            mediaStartUs: const MediaTimeUs(2000000),
            durationUs: 0,
            isInitSegment: true,
          ),
        )
        ..publish(
          HlsSegmentRecord(
            sequence: 4,
            bytes: buildEpochMedia(3),
            mediaStartUs: const MediaTimeUs(2000000),
            durationUs: 2000000,
          ),
        );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(frames, hasLength(2));

      feed
        ..publish(
          HlsSegmentRecord(
            sequence: 5,
            bytes: initA,
            mediaStartUs: const MediaTimeUs(4000000),
            durationUs: 0,
            isInitSegment: true,
          ),
        )
        ..publish(
          HlsSegmentRecord(
            sequence: 6,
            bytes: buildEpochMedia(1),
            mediaStartUs: const MediaTimeUs(4000000),
            durationUs: 2000000,
          ),
        );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(frames, hasLength(3));

      await listen.cancel();
      await sub.close();
      await feed.close();
    });
  });
}
