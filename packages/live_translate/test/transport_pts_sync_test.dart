import 'dart:typed_data';

import 'package:live_translate/live_translate.dart';
import 'package:test/test.dart';

const _request = AudioRequest(epoch: TranslationEpoch());

List<int> _box(String type, List<int> data) => [0, 0, 0, data.length + 8, ...type.codeUnits, ...data];

List<int> _init() {
  final stsd = _box('stsd', [...Uint8List(7), 1, ..._box('mp4a', Uint8List(28))]);
  final hdlr = _box('hdlr', [...Uint8List(8), ...'soun'.codeUnits]);
  final mdia = _box('mdia', [...hdlr, ..._box('minf', _box('stbl', stsd))]);
  return _box('moov', _box('trak', _box('tkhd', [...Uint8List(15), 1]) + mdia));
}

List<int> _moof(int? ms) {
  final tfhd = _box('tfhd', [0, 0, 0, 16, 0, 0, 0, 1, 0, 0, 0, 1]);
  final ticks = (ByteData(8)..setUint64(0, (ms ?? 0) * 48)).buffer.asUint8List();
  final tfdt = ms == null ? <int>[] : _box('tfdt', [1, 0, 0, 0, ...ticks]);
  final trun = _box('trun', [...Uint8List(7), 1]);
  return _box('moof', _box('traf', [...tfhd, ...tfdt, ...trun])) + _box('mdat', [1]);
}

Future<List<AudioEvent>> _hls(List<List<int>> segments) async {
  final feed = HlsSegmentFeed();
  final sub = HlsAudioSubscriber(feed);
  final events = sub.open(_request).toList();
  for (final (seq, bytes) in segments.indexed) {
    final data = Uint8List.fromList(bytes);
    feed.publish(HlsSegmentRecord(sequence: seq, bytes: data, mediaStartUs: const MediaTimeUs(0), durationUs: 1000));
  }
  sub.pollAvailable();
  await sub.close(flushQueued: true);
  await feed.close();
  return await events;
}

Iterable<int> _starts(List<AudioEvent> all) => all.whereType<AudioFrameEvent>().map((e) => e.frame.mediaStartUs.us);

void main() {
  test('CMAF anchors at tfdt, carries gaps and never unwraps a 64-bit jump', () async {
    final events = await _hls([_init(), _moof(21255201), Uint8List(0), _moof(null), _moof(100000000), _moof(1)]);
    final anchors = events.whereType<AudioAnchorEvent>().map((e) => e.anchor);
    expect(anchors.map((a) => a.mediaTimeUs.us), [21255201000, 100000000000, 1000]);
    expect(anchors.first.sourceTimeUs.us, 21255201000);
    expect(events.whereType<AudioGap>().single.missedFromUs.us, 21255222333);
    expect(_starts(events), [21255201000, 21255223333, 100000000000, 1000]);
  });

  test('MPEG-TS keeps PES timestamps across the 33-bit rollover', () async {
    List<int> packet(List<int> pts) {
      final pes = [0, 0, 1, 0xc0, 0, 16, 0x80, 0x80, 5, ...pts, 0xff, 0xf1, 0x4c, 0x80, 1, 0x1f, 0xfc, 0];
      return [0x47, 0x41, 0, 0x30, 161, ...Uint8List(161), ...pes];
    }

    final before = packet([0x2f, 255, 255, 255, 255]);
    final after = packet([0x21, 0, 1, 0, 1]);
    final events = await _hls([before, after]);
    expect(_starts(events), [95443717677, 95443717689]);
  });

  test('FLV keeps shifted tag timestamps across forward and backward jumps', () async {
    final tap = FlvAudioTagTap(requireAacSequenceHeader: false);
    final events = tap.open(_request).toList();
    for (final ms in [10, 60000, 20]) {
      tap.offerAudioTag(FlvAudioTag(timestampMs: ms, payload: Uint8List.fromList([0xaf, 1, 1])));
    }
    tap.queue.pumpNow();
    await tap.close();
    expect(_starts(await events), [10000, 60000000, 20000]);
  });
}
