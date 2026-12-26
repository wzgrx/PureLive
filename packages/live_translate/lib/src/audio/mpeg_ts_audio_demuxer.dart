import 'dart:math' as math;
import 'dart:typed_data';

import 'package:live_translate/src/contracts/audio_contracts.dart';

/// One demuxed audio access unit extracted from an MPEG-TS or raw ADTS HLS segment.
final class DemuxedAudioUnit {
  /// Creates a demuxed audio access unit.
  const new({required this.data, required this.format, required this.durationUs, this.ptsUs});

  /// Demuxed audio access-unit bytes.
  final Uint8List data;

  /// Audio format parsed from ADTS headers.
  final AudioFormat format;

  /// Nominal duration of this access unit in microseconds.
  final int durationUs;

  /// Optional PES presentation timestamp in microseconds.
  final int? ptsUs;
}

/// Real MPEG-TS (PID-tracked, multi-packet PES reassembly + PAT/PMT parsing) and
/// raw ADTS AAC demuxer & frame splitter.
final class MpegTsAudioDemuxer {
  /// Creates an MPEG-TS / ADTS demuxer.
  const new({this.maxUnitDurationUs = 200000});

  static const List<int> _adtsSampleRates = [
    96000,
    88200,
    64000,
    48000,
    44100,
    32000,
    24000,
    22050,
    16000,
    12000,
    11025,
    8000,
    7350,
  ];

  /// Maximum duration per emitted access-unit chunk (default 200 ms, strictly <= 3s).
  final int maxUnitDurationUs;

  /// Demuxes [segmentBytes] into short timestamped audio units.
  ({List<DemuxedAudioUnit> units, bool supported, String reason}) demux(
    Uint8List segmentBytes, {
    int fallbackSampleRate = 48000,
    int fallbackChannels = 2,
  }) {
    if (segmentBytes.isEmpty) {
      return (units: const [], supported: false, reason: 'empty_segment');
    }

    if (segmentBytes.length >= 8 && _looksLikeIsoBmff(segmentBytes)) {
      return (units: const [], supported: false, reason: 'unsupported_hls_container:fmp4');
    }

    if (segmentBytes.length >= 7 && segmentBytes[0] == 0xFF && (segmentBytes[1] & 0xF0) == 0xF0) {
      final adtsUnits = _splitAdtsFrames(segmentBytes);
      if (adtsUnits.isEmpty) {
        return (units: const [], supported: false, reason: 'invalid_adts_stream');
      }
      return (units: adtsUnits, supported: true, reason: '');
    }

    if (segmentBytes.length >= 188 && segmentBytes[0] == 0x47) {
      return _demuxMpegTs(segmentBytes, fallbackSampleRate: fallbackSampleRate, fallbackChannels: fallbackChannels);
    }

    return (units: const [], supported: false, reason: 'unsupported_hls_container:unknown');
  }

  static bool _looksLikeIsoBmff(Uint8List data) {
    final box = String.fromCharCodes(data.sublist(4, 8));
    return const {'ftyp', 'styp', 'moof', 'moov', 'mdat', 'sidx'}.contains(box);
  }

  ({List<DemuxedAudioUnit> units, bool supported, String reason}) _demuxMpegTs(
    Uint8List ts, {
    required int fallbackSampleRate,
    required int fallbackChannels,
  }) {
    int? pmtPid;
    int? audioPid;
    int? audioStreamType;
    var foundUnsupportedAudioType = false;

    final pesPackets = <({Uint8List es, int? ptsUs})>[];
    final currentPes = BytesBuilder(copy: false);
    var collectingPes = false;

    void flushPes() {
      if (!collectingPes || currentPes.isEmpty) {
        currentPes.clear();
        collectingPes = false;
        return;
      }
      final rawPes = currentPes.takeBytes();
      collectingPes = false;
      final parsed = _extractPesElementaryStream(rawPes);
      if (parsed != null && parsed.es.isNotEmpty) pesPackets.add(parsed);
    }

    for (var offset = 0; offset + 188 <= ts.length; offset += 188) {
      if (ts[offset] != 0x47) continue;
      final pusi = (ts[offset + 1] & 0x40) != 0;
      final pid = ((ts[offset + 1] & 0x1F) << 8) | ts[offset + 2];
      final afc = (ts[offset + 3] >> 4) & 0x03;
      if (afc == 0 || afc == 2) continue;
      var payloadStart = offset + 4;
      if (afc == 3) {
        final adaptLen = ts[offset + 4];
        payloadStart = offset + 5 + adaptLen;
      }
      final packetEnd = offset + 188;
      if (payloadStart >= packetEnd) continue;

      if (pid == 0x0000 && pusi) {
        final parsedPmt = _parsePatForPmtPid(ts, payloadStart, packetEnd);
        if (parsedPmt != null) pmtPid = parsedPmt;
        continue;
      }

      if (pmtPid != null && pid == pmtPid && pusi) {
        final pmt = _parsePmtForAudioPid(ts, payloadStart, packetEnd);
        if (pmt != null) {
          if (pmt.streamType == 0x0F) {
            audioPid = pmt.pid;
            audioStreamType = pmt.streamType;
          } else {
            foundUnsupportedAudioType = true;
          }
        }
        continue;
      }

      if (pid == 0x0001 || pid == 0x1FFF) continue;

      if (audioPid == null &&
          !foundUnsupportedAudioType &&
          pusi &&
          payloadStart + 4 <= packetEnd &&
          ts[payloadStart] == 0x00 &&
          ts[payloadStart + 1] == 0x00 &&
          ts[payloadStart + 2] == 0x01 &&
          ts[payloadStart + 3] >= 0xC0 &&
          ts[payloadStart + 3] <= 0xDF) {
        audioPid = pid;
        audioStreamType = 0x0F;
      }

      if (audioPid != null && pid == audioPid) {
        if (pusi) {
          flushPes();
          collectingPes = true;
        }
        if (collectingPes) {
          currentPes.add(Uint8List.sublistView(ts, payloadStart, packetEnd));
        }
      }
    }
    flushPes();

    if (audioPid == null) {
      return (
        units: const [],
        supported: false,
        reason: foundUnsupportedAudioType ? 'unsupported_ts_audio_codec' : 'no_audio_track_in_ts',
      );
    }
    if (audioStreamType != null && audioStreamType != 0x0F) {
      return (units: const [], supported: false, reason: 'unsupported_ts_audio_codec:$audioStreamType');
    }

    final units = <DemuxedAudioUnit>[];
    for (final pes in pesPackets) {
      final split = _splitAdtsFrames(pes.es, basePtsUs: pes.ptsUs);
      if (split.isNotEmpty) units.addAll(split);
    }

    if (units.isEmpty) {
      return (units: const [], supported: false, reason: 'no_adts_frames_in_ts');
    }
    return (units: units, supported: true, reason: '');
  }

  static int? _parsePatForPmtPid(Uint8List ts, int start, int end) {
    if (start >= end) return null;
    final pointer = ts[start];
    final secStart = start + 1 + pointer;
    if (secStart + 12 > end || ts[secStart] != 0x00) return null;
    final sectionLen = ((ts[secStart + 1] & 0x0F) << 8) | ts[secStart + 2];
    final secEnd = math.min<int>(end, secStart + 3 + sectionLen - 4);
    for (var pos = secStart + 8; pos + 4 <= secEnd; pos += 4) {
      final programNumber = (ts[pos] << 8) | ts[pos + 1];
      final pid = ((ts[pos + 2] & 0x1F) << 8) | ts[pos + 3];
      if (programNumber != 0) return pid;
    }
    return null;
  }

  static ({int pid, int streamType})? _parsePmtForAudioPid(Uint8List ts, int start, int end) {
    if (start >= end) return null;
    final pointer = ts[start];
    final secStart = start + 1 + pointer;
    if (secStart + 12 > end || ts[secStart] != 0x02) return null;
    final sectionLen = ((ts[secStart + 1] & 0x0F) << 8) | ts[secStart + 2];
    final programInfoLen = ((ts[secStart + 10] & 0x0F) << 8) | ts[secStart + 11];
    final secEnd = math.min<int>(end, secStart + 3 + sectionLen - 4);
    var pos = secStart + 12 + programInfoLen;
    ({int pid, int streamType})? fallback;
    while (pos + 5 <= secEnd) {
      final streamType = ts[pos];
      final elemPid = ((ts[pos + 1] & 0x1F) << 8) | ts[pos + 2];
      final esInfoLen = ((ts[pos + 3] & 0x0F) << 8) | ts[pos + 4];
      if (streamType == 0x0F) return (pid: elemPid, streamType: streamType);
      if (const {0x03, 0x04, 0x11, 0x81, 0x87}.contains(streamType)) {
        fallback ??= (pid: elemPid, streamType: streamType);
      }
      pos += 5 + esInfoLen;
    }
    return fallback;
  }

  static ({Uint8List es, int? ptsUs})? _extractPesElementaryStream(Uint8List pes) {
    if (pes.length < 9) return null;
    if (pes[0] != 0x00 || pes[1] != 0x00 || pes[2] != 0x01) return null;
    final streamId = pes[3];
    if (streamId < 0xC0 || streamId > 0xDF) return null;
    final flags = pes[7];
    final headerDataLen = pes[8];
    final esStart = 9 + headerDataLen;
    if (esStart >= pes.length) return null;

    int? ptsUs;
    if ((flags & 0x80) != 0 && headerDataLen >= 5 && pes.length >= 14) {
      final p0 = (pes[9] >> 1) & 0x07;
      final p1 = (pes[10] << 7) | ((pes[11] >> 1) & 0x7F);
      final p2 = (pes[12] << 7) | ((pes[13] >> 1) & 0x7F);
      final pts90k = (p0 << 30) | (p1 << 15) | p2;
      ptsUs = (pts90k * 1000000) ~/ 90000;
    }
    return (es: Uint8List.sublistView(pes, esStart), ptsUs: ptsUs);
  }

  List<DemuxedAudioUnit> _splitAdtsFrames(Uint8List es, {int? basePtsUs}) {
    final frames = <DemuxedAudioUnit>[];
    var offset = 0;
    var elapsedUs = 0;

    final chunkBuilder = BytesBuilder(copy: false);
    var chunkDurationUs = 0;
    int? chunkStartPtsUs;
    AudioFormat? chunkFormat;

    void flushChunk() {
      final fmt = chunkFormat;
      if (chunkBuilder.isEmpty || fmt == null || chunkDurationUs <= 0) {
        chunkBuilder.clear();
        chunkFormat = null;
        chunkDurationUs = 0;
        chunkStartPtsUs = null;
        return;
      }
      frames.add(
        DemuxedAudioUnit(
          data: chunkBuilder.takeBytes(),
          format: fmt,
          durationUs: chunkDurationUs,
          ptsUs: chunkStartPtsUs,
        ),
      );
      chunkFormat = null;
      chunkDurationUs = 0;
      chunkStartPtsUs = null;
    }

    while (offset + 7 <= es.length) {
      if (es[offset] != 0xFF || (es[offset + 1] & 0xF0) != 0xF0) {
        offset++;
        continue;
      }
      final freqIdx = (es[offset + 2] >> 2) & 0x0F;
      final chanCfg = ((es[offset + 2] & 0x01) << 2) | ((es[offset + 3] >> 6) & 0x03);
      final frameLen = ((es[offset + 3] & 0x03) << 11) | (es[offset + 4] << 3) | ((es[offset + 5] >> 5) & 0x07);
      if (frameLen < 7 || offset + frameLen > es.length) break;

      final sampleRate = freqIdx < _adtsSampleRates.length ? _adtsSampleRates[freqIdx] : 48000;
      final channels = chanCfg >= 1 && chanCfg <= 7 ? (chanCfg == 7 ? 8 : chanCfg) : 2;
      final format = AudioFormat(encoding: AudioEncoding.aac, sampleRate: sampleRate, channels: channels);
      final frameDurationUs = (1024 * 1000000) ~/ math.max<int>(8000, sampleRate);

      if (chunkFormat != null && (chunkFormat != format || chunkDurationUs + frameDurationUs > maxUnitDurationUs)) {
        flushChunk();
      }
      chunkFormat ??= format;
      chunkStartPtsUs ??= basePtsUs != null ? basePtsUs + elapsedUs : null;
      chunkBuilder.add(Uint8List.sublistView(es, offset, offset + frameLen));
      chunkDurationUs += frameDurationUs;
      elapsedUs += frameDurationUs;
      offset += frameLen;
    }
    flushChunk();
    return frames;
  }
}
