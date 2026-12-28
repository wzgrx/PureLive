import 'dart:math' as math;
import 'dart:typed_data';

import 'package:live_translate/src/audio/mpeg_ts_audio_demuxer.dart';
import 'package:live_translate/src/contracts/audio_contracts.dart';

/// Immutable audio track metadata extracted from an ISO-BMFF / CMAF fMP4 init segment (`moov`).
final class Fmp4AudioTrackConfig {
  /// Creates an fMP4 audio track configuration.
  const new({
    required this.trackId,
    required this.timescale,
    required this.sampleRate,
    required this.channels,
    required this.audioObjectType,
    required this.audioSpecificConfig,
    this.defaultSampleDuration = 1024,
    this.defaultSampleSize = 0,
  });

  /// ISO-BMFF `tkhd` / `trex` track identifier for the `soun` track.
  final int trackId;

  /// Track media timescale from `mdhd` (ticks per second, e.g. `48000`).
  final int timescale;

  /// Decoded audio sample rate in Hz (e.g. `48000`, `44100`).
  final int sampleRate;

  /// Audio channel count (`1` or `2`).
  final int channels;

  /// MPEG-4 Audio Object Type (`2` = AAC-LC, `5` = HE-AAC, `29` = HE-AACv2).
  final int audioObjectType;

  /// Raw `AudioSpecificConfig` bytes (`esds` DecoderSpecificInfo, e.g. `0x11 0x90`).
  final Uint8List audioSpecificConfig;

  /// Default sample duration from `mvex -> trex` in [timescale] ticks.
  final int defaultSampleDuration;

  /// Default sample size from `mvex -> trex` in bytes (`0` if per-sample sizes are in `trun`).
  final int defaultSampleSize;

  /// Audio format corresponding to this track.
  AudioFormat get format => AudioFormat(encoding: AudioEncoding.aac, sampleRate: sampleRate, channels: channels);
}

/// Pure-Dart ISO-BMFF / CMAF fMP4 AAC audio demuxer (`#EXT-X-MAP` init + `emsg`/`moof`/`mdat`).
///
/// Supports modern CMAF livestreams (Twitch Enhanced Broadcasting, YouTube Live, Bilibili,
/// Douyin, CHZZK) that carry fragmented MP4 segments with one or more `moof` + `mdat` chunks
/// per HLS segment.
final class Fmp4AudioDemuxer {
  /// Creates a CMAF fMP4 AAC audio demuxer.
  const new({this.maxUnitDurationUs = 200000});

  /// Maximum duration per emitted ADTS-wrapped audio unit (default 200 ms).
  final int maxUnitDurationUs;

  static const Set<String> _topLevelBoxes = {
    'ftyp',
    'styp',
    'moov',
    'moof',
    'mdat',
    'emsg',
    'sidx',
    'prft',
    'free',
    'skip',
    'uuid',
  };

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

  /// Returns `true` if [data] starts with a valid ISO-BMFF / CMAF box header.
  static bool looksLikeFmp4(Uint8List data) {
    final box = _readBoxHeader(data, 0, data.length);
    return box != null && _topLevelBoxes.contains(box.type);
  }

  /// Returns `true` if [data] contains a top-level `moov` init box.
  static bool hasMoovBox(Uint8List data) {
    var pos = 0;
    while (pos + 8 <= data.length) {
      final box = _readBoxHeader(data, pos, data.length);
      if (box == null) return false;
      if (box.type == 'moov') return true;
      pos = box.end;
    }
    return false;
  }

  /// Returns `true` if [data] contains a top-level `moof` media fragment box.
  static bool hasMoofBox(Uint8List data) {
    var pos = 0;
    while (pos + 8 <= data.length) {
      final box = _readBoxHeader(data, pos, data.length);
      if (box == null) return false;
      if (box.type == 'moof') return true;
      pos = box.end;
    }
    return false;
  }

  static const int _maxSafeSignedMicros = 0x7FFFFFFFFFFFFFFF;
  static const int _maxDirectSecondQuotient = 9223372036853; // floor((2^63-1) / 1e6) - 1

  static int _ticksToMicros(int ticks, int timescale) {
    final safeScale = timescale > 0 ? timescale : 48000;
    if (ticks >= 0) {
      final sec = ticks ~/ safeScale;
      if (sec <= _maxDirectSecondQuotient) {
        return sec * 1000000 + ((ticks % safeScale) * 1000000) ~/ safeScale;
      }
    }
    // Unsigned 64-bit fallback (covers full ISO-BMFF uint64 tfdt without signed wraparound).
    final exact = (BigInt.from(ticks).toUnsigned(64) * BigInt.from(1000000)) ~/ BigInt.from(safeScale);
    final limit = BigInt.from(_maxSafeSignedMicros);
    return (exact > limit ? limit : exact).toInt();
  }

  /// Extracts AAC audio track metadata from a CMAF `#EXT-X-MAP` init segment (`ftyp` + `moov`).
  static Fmp4AudioTrackConfig? parseInitSegment(Uint8List data) {
    final moov = _findChildBox(data, 0, data.length, 'moov');
    if (moov == null) return null;

    // Collect `mvex -> trex` defaults keyed by trackId.
    final trexByTrack = <int, ({int duration, int size})>{};
    final mvex = _findChildBox(data, moov.payloadStart, moov.end, 'mvex');
    if (mvex != null) {
      for (final trex in _iterChildBoxes(data, mvex.payloadStart, mvex.end, 'trex')) {
        if (trex.payloadLength < 20) continue;
        final bd = ByteData.sublistView(data, trex.payloadStart, trex.end);
        final tid = bd.getUint32(4);
        final defDur = bd.getUint32(12);
        final defSize = bd.getUint32(16);
        trexByTrack[tid] = (duration: defDur, size: defSize);
      }
    }

    for (final trak in _iterChildBoxes(data, moov.payloadStart, moov.end, 'trak')) {
      final mdia = _findChildBox(data, trak.payloadStart, trak.end, 'mdia');
      if (mdia == null) continue;
      final hdlr = _findChildBox(data, mdia.payloadStart, mdia.end, 'hdlr');
      if (hdlr == null || hdlr.payloadLength < 12) continue;
      final handlerType = String.fromCharCodes(data.sublist(hdlr.payloadStart + 8, hdlr.payloadStart + 12));
      if (handlerType != 'soun') continue;

      final tkhd = _findChildBox(data, trak.payloadStart, trak.end, 'tkhd');
      final trackId = tkhd == null ? null : _parseTkhdTrackId(data, tkhd);
      if (trackId == null || trackId <= 0) continue;

      final mdhd = _findChildBox(data, mdia.payloadStart, mdia.end, 'mdhd');
      final timescale = (mdhd == null ? null : _parseMdhdTimescale(data, mdhd)) ?? 48000;

      final minf = _findChildBox(data, mdia.payloadStart, mdia.end, 'minf');
      final stbl = minf == null ? null : _findChildBox(data, minf.payloadStart, minf.end, 'stbl');
      final stsd = stbl == null ? null : _findChildBox(data, stbl.payloadStart, stbl.end, 'stsd');
      if (stsd == null || stsd.payloadLength < 8) continue;

      final mp4a = _findChildBox(data, stsd.payloadStart + 8, stsd.end, 'mp4a');
      if (mp4a == null || mp4a.payloadLength < 28) continue;

      final mp4aBd = ByteData.sublistView(data, mp4a.payloadStart, mp4a.end);
      final qtVersion = mp4aBd.getUint16(8);
      final boxChannels = mp4aBd.getUint16(16);
      final boxSampleRate = mp4aBd.getUint16(24);
      final childOffset = switch (qtVersion) {
        1 => 44,
        2 => 64,
        _ => 28,
      };
      var asc = Uint8List(0);
      if (mp4a.payloadLength >= childOffset + 8) {
        final esds = _findChildBox(data, mp4a.payloadStart + childOffset, mp4a.end, 'esds');
        if (esds != null) {
          asc = _parseEsdsAudioSpecificConfig(data, esds) ?? Uint8List(0);
        }
      }

      final parsedAsc = _parseAscParams(asc);
      final aot = parsedAsc?.aot ?? 2;
      final sr = parsedAsc?.sampleRate ?? (boxSampleRate > 0 ? boxSampleRate : timescale);
      final rawCh = parsedAsc?.channels ?? (boxChannels > 0 ? boxChannels : 2);
      // Reject unsupported multichannel AAC (>2ch) instead of silently labeling it stereo.
      if (rawCh < 1 || rawCh > 2) continue;
      final ch = rawCh;
      final effectiveAsc = asc.length >= 2 ? Uint8List.fromList(asc) : _buildDefaultAsc(aot, sr, ch);
      final trex = trexByTrack[trackId];

      return Fmp4AudioTrackConfig(
        trackId: trackId,
        timescale: timescale > 0 ? timescale : sr,
        sampleRate: sr > 0 ? sr : 48000,
        channels: ch,
        audioObjectType: aot,
        audioSpecificConfig: effectiveAsc,
        defaultSampleDuration: (trex != null && trex.duration > 0) ? trex.duration : 1024,
        defaultSampleSize: trex?.size ?? 0,
      );
    }
    return null;
  }

  /// Demuxes all AAC audio frames from a CMAF fMP4 media segment (`emsg`/`styp`/`moof`/`mdat`).
  ///
  /// When [skipLeadingUs] is positive, skips individual AAC samples at exact frame boundaries
  /// whose cumulative end time falls within [skipLeadingUs] so LL-HLS partial-parent
  /// compensation never replays already-emitted frames or drops trailing samples.
  ({List<DemuxedAudioUnit> units, int skippedUs, bool supported, String reason}) demuxMediaSegment(
    Uint8List data, {
    required Fmp4AudioTrackConfig track,
    int skipLeadingUs = 0,
  }) {
    final frames = <DemuxedAudioUnit>[];
    final chunkBuilder = BytesBuilder(copy: false);
    var chunkDurationUs = 0;
    int? chunkStartPtsUs;

    void flushChunk() {
      if (chunkBuilder.isEmpty || chunkDurationUs <= 0) {
        chunkBuilder.clear();
        chunkDurationUs = 0;
        chunkStartPtsUs = null;
        return;
      }
      frames.add(
        DemuxedAudioUnit(
          data: chunkBuilder.takeBytes(),
          format: track.format,
          durationUs: chunkDurationUs,
          ptsUs: chunkStartPtsUs,
          audioSpecificConfig: track.audioSpecificConfig,
          audioObjectType: track.audioObjectType,
        ),
      );
      chunkDurationUs = 0;
      chunkStartPtsUs = null;
    }

    // Collect top-level boxes so each `moof` can pair with its subsequent `mdat`.
    final topBoxes = <_IsoBox>[];
    var pos = 0;
    while (pos + 8 <= data.length) {
      final box = _readBoxHeader(data, pos, data.length);
      if (box == null) break;
      topBoxes.add(box);
      pos = box.end;
    }

    if (topBoxes.isEmpty) {
      return (units: const [], skippedUs: 0, supported: false, reason: 'unsupported_hls_container:fmp4');
    }

    final mdatBoxes = [
      for (final b in topBoxes)
        if (b.type == 'mdat') b,
    ];
    bool isInsideMdat(int start, int end, _IsoBox? preferred) {
      if (preferred != null && start >= preferred.payloadStart && end <= preferred.end) return true;
      for (final m in mdatBoxes) {
        if (start >= m.payloadStart && end <= m.end) return true;
      }
      return false;
    }

    final timescale = track.timescale > 0 ? track.timescale : track.sampleRate;
    final defaultFrameDurUs = (1024 * 1000000) ~/ math.max<int>(7350, track.sampleRate);
    var sawMoof = false;
    var elapsedAudioUs = 0;
    var actualSkippedUs = 0;

    for (var bi = 0; bi < topBoxes.length; bi++) {
      final box = topBoxes[bi];
      if (box.type != 'moof') continue;
      sawMoof = true;

      // Pair with the next `mdat` box (if any) as fallback data origin when `data_offset` is omitted.
      _IsoBox? pairedMdat;
      for (var mj = bi + 1; mj < topBoxes.length; mj++) {
        if (topBoxes[mj].type == 'mdat') {
          pairedMdat = topBoxes[mj];
          break;
        }
        if (topBoxes[mj].type == 'moof') break;
      }

      for (final traf in _iterChildBoxes(data, box.payloadStart, box.end, 'traf')) {
        final tfhd = _findChildBox(data, traf.payloadStart, traf.end, 'tfhd');
        if (tfhd == null || tfhd.payloadLength < 8) continue;

        final tfhdBd = ByteData.sublistView(data, tfhd.payloadStart, tfhd.end);
        final tfhdFlags = tfhdBd.getUint32(0) & 0xFFFFFF;
        final tid = tfhdBd.getUint32(4);
        if (tid != track.trackId) continue;

        var tfhdOff = 8;
        int? baseDataOffset;
        if ((tfhdFlags & 0x000001) != 0) {
          if (tfhdOff + 8 > tfhd.payloadLength) continue;
          baseDataOffset = tfhdBd.getUint64(tfhdOff);
          tfhdOff += 8;
        }
        if ((tfhdFlags & 0x000002) != 0) tfhdOff += 4; // sample_description_index
        var defaultDuration = track.defaultSampleDuration;
        if ((tfhdFlags & 0x000008) != 0 && tfhdOff + 4 <= tfhd.payloadLength) {
          defaultDuration = tfhdBd.getUint32(tfhdOff);
          tfhdOff += 4;
        }
        var defaultSize = track.defaultSampleSize;
        if ((tfhdFlags & 0x000010) != 0 && tfhdOff + 4 <= tfhd.payloadLength) {
          defaultSize = tfhdBd.getUint32(tfhdOff);
          tfhdOff += 4;
        }

        var decodeTime = 0;
        var hasDecodeTime = false;
        final tfdt = _findChildBox(data, traf.payloadStart, traf.end, 'tfdt');
        if (tfdt != null && tfdt.payloadLength >= 8) {
          final tfdtBd = ByteData.sublistView(data, tfdt.payloadStart, tfdt.end);
          final version = tfdtBd.getUint8(0);
          if (version == 1 && tfdt.payloadLength >= 12) {
            decodeTime = tfdtBd.getUint64(4);
            hasDecodeTime = true;
          } else if (version == 0) {
            decodeTime = tfdtBd.getUint32(4);
            hasDecodeTime = true;
          }
        }

        var cursorOffset = baseDataOffset ?? pairedMdat?.payloadStart ?? box.start;
        for (final trun in _iterChildBoxes(data, traf.payloadStart, traf.end, 'trun')) {
          if (trun.payloadLength < 8) continue;
          final trunBd = ByteData.sublistView(data, trun.payloadStart, trun.end);
          final trunFlags = trunBd.getUint32(0) & 0xFFFFFF;
          final sampleCount = trunBd.getUint32(4);
          var trunOff = 8;

          int? dataOffset;
          if ((trunFlags & 0x000001) != 0) {
            if (trunOff + 4 > trun.payloadLength) continue;
            dataOffset = trunBd.getInt32(trunOff);
            trunOff += 4;
          }
          if ((trunFlags & 0x000004) != 0) trunOff += 4; // first_sample_flags

          var samplePos = dataOffset != null ? (baseDataOffset ?? box.start) + dataOffset : cursorOffset;

          final hasDuration = (trunFlags & 0x000100) != 0;
          final hasSize = (trunFlags & 0x000200) != 0;
          final hasFlags = (trunFlags & 0x000400) != 0;
          final hasCto = (trunFlags & 0x000800) != 0;
          final entryBytes = (hasDuration ? 4 : 0) + (hasSize ? 4 : 0) + (hasFlags ? 4 : 0) + (hasCto ? 4 : 0);

          if (!hasSize && (defaultSize <= 0 || defaultSize > 8184)) continue;
          final maxSamplesByPayload = entryBytes > 0
              ? (trun.payloadLength - trunOff) ~/ entryBytes
              : math.min<int>(sampleCount, (data.length ~/ math.max<int>(1, defaultSize)) + 1);
          final boundedCount = math.min<int>(math.min<int>(sampleCount, maxSamplesByPayload), 65536);

          for (var i = 0; i < boundedCount; i++) {
            if (trunOff + entryBytes > trun.payloadLength) break;
            var dur = defaultDuration;
            if (hasDuration) {
              dur = trunBd.getUint32(trunOff);
              trunOff += 4;
            }
            var sz = defaultSize;
            if (hasSize) {
              sz = trunBd.getUint32(trunOff);
              trunOff += 4;
            }
            if (hasFlags) trunOff += 4;
            if (hasCto) trunOff += 4;

            // ADTS 13-bit frame_length caps payload at 8191 - 7 = 8184 bytes, and every sample must lie
            // strictly inside an `mdat` payload so MP4 metadata boxes are never emitted as AAC.
            if (sz <= 0 ||
                sz > 8184 ||
                samplePos < 0 ||
                samplePos + sz > data.length ||
                !isInsideMdat(samplePos, samplePos + sz, pairedMdat)) {
              samplePos += math.max<int>(0, sz);
              decodeTime += dur;
              continue;
            }

            final framePtsUs = hasDecodeTime ? _ticksToMicros(decodeTime, timescale) : null;
            final frameDurUs = dur > 0 ? _ticksToMicros(dur, timescale) : defaultFrameDurUs;
            elapsedAudioUs += frameDurUs;
            if (skipLeadingUs > 0 && elapsedAudioUs <= skipLeadingUs) {
              actualSkippedUs += frameDurUs;
              samplePos += sz;
              decodeTime += dur;
              continue;
            }

            if (chunkDurationUs > 0 && chunkDurationUs + frameDurUs > maxUnitDurationUs) {
              flushChunk();
            }
            chunkStartPtsUs ??= framePtsUs;
            chunkBuilder
              ..add(
                _buildAdtsHeader(
                  sz,
                  aot: track.audioObjectType,
                  sampleRate: track.sampleRate,
                  channels: track.channels,
                ),
              )
              ..add(Uint8List.sublistView(data, samplePos, samplePos + sz));
            chunkDurationUs += frameDurUs;

            samplePos += sz;
            decodeTime += dur;
          }
          cursorOffset = samplePos;
        }
      }
    }

    flushChunk();
    if (!sawMoof && frames.isEmpty) {
      return (units: const [], skippedUs: 0, supported: false, reason: 'unsupported_hls_container:fmp4');
    }
    return (units: frames, skippedUs: actualSkippedUs, supported: true, reason: '');
  }

  static Uint8List _buildAdtsHeader(
    int aacPayloadLen, {
    required int aot,
    required int sampleRate,
    required int channels,
  }) {
    final frameLen = aacPayloadLen + 7;
    // ADTS 2-bit profile stores (AOT - 1), clamped to LC (1) for HE-AAC/extended AOTs while
    // full AudioSpecificConfig travels on DemuxedAudioUnit -> TimedAudioFrame.
    final profile = (aot >= 1 && aot <= 4) ? (aot - 1) : 1;
    final freqIdx = _adtsSampleRates.indexOf(sampleRate);
    final sf = freqIdx >= 0 ? freqIdx : 3; // 48000 Hz fallback
    final ch = channels.clamp(1, 7);
    return Uint8List.fromList([
      0xFF,
      0xF1, // MPEG-4, Layer 0, no CRC
      ((profile & 0x03) << 6) | ((sf & 0x0F) << 2) | ((ch >> 2) & 0x01),
      ((ch & 0x03) << 6) | ((frameLen >> 11) & 0x03),
      (frameLen >> 3) & 0xFF,
      ((frameLen & 0x07) << 5) | 0x1F,
      0xFC,
    ]);
  }

  static Uint8List _buildDefaultAsc(int aot, int sampleRate, int channels) {
    final freqIdx = _adtsSampleRates.indexOf(sampleRate);
    final sf = freqIdx >= 0 ? freqIdx : 3;
    final asc = ((aot.clamp(1, 31) << 11) | ((sf & 0x0F) << 7) | ((channels.clamp(1, 7) & 0x0F) << 3)) & 0xFFFF;
    return Uint8List.fromList([(asc >> 8) & 0xFF, asc & 0xFF]);
  }

  static int? _parseTkhdTrackId(Uint8List data, _IsoBox tkhd) {
    if (tkhd.payloadLength < 16) return null;
    final bd = ByteData.sublistView(data, tkhd.payloadStart, tkhd.end);
    final version = bd.getUint8(0);
    if (version == 1) {
      return tkhd.payloadLength >= 24 ? bd.getUint32(20) : null;
    }
    return bd.getUint32(12);
  }

  static int? _parseMdhdTimescale(Uint8List data, _IsoBox mdhd) {
    if (mdhd.payloadLength < 16) return null;
    final bd = ByteData.sublistView(data, mdhd.payloadStart, mdhd.end);
    final version = bd.getUint8(0);
    if (version == 1) {
      return mdhd.payloadLength >= 24 ? bd.getUint32(20) : null;
    }
    return bd.getUint32(12);
  }

  static Uint8List? _parseEsdsAudioSpecificConfig(Uint8List data, _IsoBox esds) {
    if (esds.payloadLength < 8) return null;
    final pos = esds.payloadStart + 4; // skip FullBox version + flags
    final end = esds.end;
    return _scanDescriptorForAsc(data, pos, end);
  }

  static Uint8List? _scanDescriptorForAsc(Uint8List data, int start, int end) {
    var pos = start;
    while (pos + 2 <= end) {
      final tag = data[pos++];
      var len = 0;
      var count = 0;
      while (pos < end && count < 4) {
        final b = data[pos++];
        len = (len << 7) | (b & 0x7F);
        count++;
        if ((b & 0x80) == 0) break;
      }
      final bodyEnd = math.min<int>(end, pos + len);
      if (tag == 0x03) {
        // ES_Descriptor: 2B ES_ID + 1B flags
        var inner = pos + 3;
        if (pos + 3 <= bodyEnd) {
          final flags = data[pos + 2];
          if ((flags & 0x80) != 0) inner += 2; // streamDependenceFlag
          if ((flags & 0x40) != 0 && inner < bodyEnd) inner += 1 + data[inner]; // URL_Flag
          if ((flags & 0x20) != 0) inner += 2; // OCRstreamFlag
          if (inner < bodyEnd) {
            final found = _scanDescriptorForAsc(data, inner, bodyEnd);
            if (found != null) return found;
          }
        }
      } else if (tag == 0x04) {
        // DecoderConfigDescriptor: 13B header (objectTypeIndication + streamType + bufferSizeDB + max/avg bitrate)
        if (pos + 13 <= bodyEnd) {
          final oti = data[pos];
          if (oti == 0x40 || (oti >= 0x66 && oti <= 0x68)) {
            final found = _scanDescriptorForAsc(data, pos + 13, bodyEnd);
            if (found != null) return found;
          }
        }
      } else if (tag == 0x05) {
        // DecoderSpecificInfo = AudioSpecificConfig
        if (bodyEnd > pos) {
          return Uint8List.fromList(Uint8List.sublistView(data, pos, bodyEnd));
        }
      }
      pos = bodyEnd;
    }
    return null;
  }

  static ({int aot, int sampleRate, int channels})? _parseAscParams(Uint8List asc) {
    if (asc.length < 2) return null;
    final reader = _BitReader(asc);
    var aot = reader.readBits(5);
    if (aot == 31) aot = 32 + reader.readBits(6);
    final freqIdx = reader.readBits(4);
    final sr = freqIdx == 0x0F
        ? reader.readBits(24)
        : (freqIdx >= 0 && freqIdx < _adtsSampleRates.length ? _adtsSampleRates[freqIdx] : 48000);
    final chCfg = reader.readBits(4);
    final ch = chCfg >= 1 && chCfg <= 7 ? (chCfg == 7 ? 8 : chCfg) : 2;
    return (aot: aot > 0 ? aot : 2, sampleRate: sr > 0 ? sr : 48000, channels: ch);
  }

  static _IsoBox? _readBoxHeader(Uint8List data, int offset, int limit) {
    if (offset < 0 || offset + 8 > limit) return null;
    final bd = ByteData.sublistView(data, offset, offset + 8);
    var size = bd.getUint32(0);
    final type = String.fromCharCodes(data.sublist(offset + 4, offset + 8));
    var headerSize = 8;
    if (size == 1) {
      if (offset + 16 > limit) return null;
      size = ByteData.sublistView(data, offset + 8, offset + 16).getUint64(0);
      headerSize = 16;
    } else if (size == 0) {
      size = limit - offset;
    }
    if (size < headerSize || offset + size > limit) return null;
    return _IsoBox(type: type, start: offset, payloadStart: offset + headerSize, end: offset + size);
  }

  static _IsoBox? _findChildBox(Uint8List data, int start, int end, String targetType) {
    var pos = start;
    while (pos + 8 <= end) {
      final box = _readBoxHeader(data, pos, end);
      if (box == null) return null;
      if (box.type == targetType) return box;
      pos = box.end;
    }
    return null;
  }

  static Iterable<_IsoBox> _iterChildBoxes(Uint8List data, int start, int end, String targetType) sync* {
    var pos = start;
    while (pos + 8 <= end) {
      final box = _readBoxHeader(data, pos, end);
      if (box == null) return;
      if (box.type == targetType) yield box;
      pos = box.end;
    }
  }
}

final class _IsoBox {
  const new({required this.type, required this.start, required this.payloadStart, required this.end});
  final String type;
  final int start;
  final int payloadStart;
  final int end;
  int get payloadLength => end - payloadStart;
}

final class _BitReader {
  new(this._bytes);
  final Uint8List _bytes;
  int _bitPos = 0;

  int readBits(int count) {
    var out = 0;
    for (var i = 0; i < count; i++) {
      final byteIdx = _bitPos >> 3;
      if (byteIdx >= _bytes.length) return out << (count - i);
      final bitIdx = 7 - (_bitPos & 7);
      out = (out << 1) | ((_bytes[byteIdx] >> bitIdx) & 1);
      _bitPos++;
    }
    return out;
  }
}
