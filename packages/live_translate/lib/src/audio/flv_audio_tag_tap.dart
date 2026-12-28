import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:live_translate/src/audio/bounded_audio_queue.dart';
import 'package:live_translate/src/audio/flv_byte_buffer.dart';
import 'package:live_translate/src/contracts/audio_contracts.dart';
import 'package:live_translate/src/contracts/translation_time.dart';

/// Parsed FLV audio tag emitted by an existing FLV Splicer / Relay output.
final class FlvAudioTag {
  /// Creates an FLV audio tag container.
  const new({required this.timestampMs, required this.payload, this.discontinuity = false});

  /// Output FLV timestamp in milliseconds.
  final int timestampMs;

  /// Raw FLV audio tag payload (starting with soundFormat/rate/size/type byte).
  final Uint8List payload;

  /// Whether an upstream discontinuity occurred prior to this tag.
  final bool discontinuity;
}

/// Passive fan-out host mounted inside/after an FLV Splicer output path.
///
/// Preserves playback backpressure while passively feeding attached
/// [FlvAudioTagTap] observers with zero additional upstream HTTP connections
/// and full exception isolation.
final class FlvSplicerTapHost {
  final Set<FlvAudioTagTap> _taps = <FlvAudioTagTap>{};
  bool _closed = false;

  /// Number of registered taps actively capturing right now.
  int get activeTapCount => _taps.where((t) => t.isCapturing).length;

  /// Total registered tap instances.
  int get registeredTapCount => _taps.length;

  /// Registers a passive [FlvAudioTagTap] observer.
  void attachTap(FlvAudioTagTap tap) {
    if (_closed) return;
    _taps.add(tap);
  }

  /// Detaches a passive [FlvAudioTagTap] observer.
  void detachTap(FlvAudioTagTap tap) => _taps.remove(tap);

  /// Wraps a single-subscription playback FLV byte stream in a pass-through
  /// transformer that preserves playback backpressure and isolates tap errors.
  Stream<List<int>> tapPlaybackStream(Stream<List<int>> splicedPlaybackStream) {
    return splicedPlaybackStream.transform(
      StreamTransformer<List<int>, List<int>>.fromHandlers(
        handleData: (chunk, sink) {
          sink.add(chunk);
          if (!_closed && chunk.isNotEmpty && _taps.isNotEmpty) {
            Uint8List? view;
            for (final tap in _taps.toList(growable: false)) {
              if (!tap.isCapturing) continue;
              view ??= chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
              try {
                tap.addFlvBytes(view);
              } on Object {
                // Never propagate translation tap failures into playback.
              }
            }
          }
        },
        handleError: (error, stackTrace, sink) => sink.addError(error, stackTrace),
        handleDone: (sink) => sink.close(),
      ),
    );
  }

  /// Directly fans out already-spliced FLV bytes synchronously without blocking.
  void onSplicedBytes(Uint8List chunk) {
    if (_closed || chunk.isEmpty || _taps.isEmpty) return;
    for (final tap in _taps.toList(growable: false)) {
      if (!tap.isCapturing) continue;
      try {
        tap.addFlvBytes(chunk);
      } on Object {
        // Isolate tap failures from playback.
      }
    }
  }

  /// Directly fans out a pre-parsed FLV audio tag without blocking.
  void onSplicedTag(FlvAudioTag tag) {
    if (_closed || _taps.isEmpty) return;
    for (final tap in _taps.toList(growable: false)) {
      if (!tap.isCapturing) continue;
      try {
        tap.offerAudioTag(tag);
      } on Object {
        // Isolate tap failures from playback.
      }
    }
  }

  /// Closes this fan-out host and detaches all taps.
  void close() {
    _closed = true;
    _taps.clear();
  }
}

/// Passive non-blocking FLV audio tag tap attached after the FLV Splicer output.
///
/// Guarantees zero extra upstream connections, honest format advertisement,
/// strict FLV audio codec validation, and bounded mid-stream tag resynchronization.
final class FlvAudioTagTap implements AudioSource {
  /// Creates an FLV audio tag tap.
  new({
    int maxQueueDurationUs = BoundedAudioQueue.defaultMaxDurationUs,
    int maxQueueBytes = BoundedAudioQueue.defaultMaxBytes,
    this.wrapAacWithAdts = false,
    this.requireAacSequenceHeader = true,
    this.discontinuityJumpThresholdUs = 5000000,
    this.pcmDecoder,
    this.decodedPcmFormat = AudioFormat.pcm16kMono,
    this._tapHost,
    int Function()? monotonicClockUs,
  }) : _queue = BoundedAudioQueue(maxDurationUs: maxQueueDurationUs, maxBytes: maxQueueBytes),
       _monotonicClockUs = monotonicClockUs ?? TranslationClock.nowUs {
    _tapHost?.attachTap(this);
  }

  static const List<int> _aacSampleRates = [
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

  final FlvSplicerTapHost? _tapHost;
  final BoundedAudioQueue _queue;

  /// Whether raw AAC frames should be wrapped with a 7-byte ADTS header.
  final bool wrapAacWithAdts;

  /// Whether raw AAC audio frames must wait for a valid AudioSpecificConfig (`aacPacketType == 0`)
  /// before being emitted so frames are never wrapped with fabricated default 48 kHz / 2ch headers.
  final bool requireAacSequenceHeader;

  /// PTS jump threshold in microseconds triggering anchor refresh.
  final int discontinuityJumpThresholdUs;

  /// Optional decoder turning compressed AAC into uncompressed PCM.
  final AudioPayloadDecoder? pcmDecoder;

  /// Output PCM format when [pcmDecoder] is supplied.
  final AudioFormat decodedPcmFormat;
  final int Function() _monotonicClockUs;

  TranslationEpoch _epoch = const TranslationEpoch();
  TimelineAnchor? _anchor;
  int _sequence = 0;
  int? _lastSourcePtsUs;
  int _sampleRate = 48000;
  int _channels = 2;
  AudioEncoding _detectedEncoding = AudioEncoding.aac;
  int _aacAudioObjectType = 2;
  int _aacSampleRateIndex = 3;
  Uint8List? _aacSequenceHeader;
  bool _hasValidAacConfig = false;
  int _droppedPreAscFrames = 0;
  bool _reportedMissingAscInEpoch = false;
  int _unsupportedCodecCount = 0;
  bool _reportedUnsupportedInEpoch = false;
  bool _capturing = false;
  bool _closed = false;

  static const int _maxResyncWindowBytes = 64 * 1024;
  static const int _maxPlausibleFlvTagBytes = 4 * 1024 * 1024;
  final SlidingByteBuffer _parserBuffer = SlidingByteBuffer();
  bool _headerParsed = false;
  bool _needsResync = false;
  StreamSubscription<List<int>>? _tapSub;

  /// Always `0`: this tap never opens its own upstream HTTP connection.
  int get upstreamConnectionCount => 0;

  /// Whether a consumer is currently capturing frames from this tap.
  bool get isCapturing => _capturing && !_closed;

  /// Underlying bounded audio queue.
  BoundedAudioQueue get queue => _queue;

  /// Latest parsed AAC AudioSpecificConfig payload, if received.
  Uint8List? get aacSequenceHeader => _aacSequenceHeader;

  /// Whether a valid AAC AudioSpecificConfig has been parsed for the current stream.
  bool get hasValidAacConfig => _hasValidAacConfig;

  /// Number of raw AAC tags dropped before a valid AudioSpecificConfig arrived.
  int get droppedPreAscFrames => _droppedPreAscFrames;

  /// Latest parsed AAC Audio Object Type (`2` = LC, `5` = HE-AAC, `29` = HE-AACv2).
  int get aacAudioObjectType => _aacAudioObjectType;

  /// Latest detected sample rate in Hz.
  int get sampleRate => _sampleRate;

  /// Latest detected channel count.
  int get channels => _channels;

  /// Count of rejected unsupported FLV audio codec tags.
  int get unsupportedCodecCount => _unsupportedCodecCount;

  @override
  AudioSourceCapabilities get capabilities => AudioSourceCapabilities(
    kind: AudioSourceKind.flvAudioTap,
    supportedFormats: pcmDecoder != null
        ? [decodedPcmFormat]
        : [AudioFormat(encoding: _detectedEncoding, sampleRate: _sampleRate, channels: _channels)],
  );

  @override
  Stream<AudioEvent> open(AudioRequest request) {
    if (_closed) {
      return Stream<AudioEvent>.value(AudioSourceEnded(epoch: request.epoch, reason: 'already_closed'));
    }
    _resetForEpoch(request.epoch, resetParser: true);
    _capturing = true;
    return _queue.reopenStream(
      onListen: () {
        if (!_closed) _capturing = true;
      },
      onCancel: stopCapture,
    );
  }

  /// Stops active parsing/queueing immediately so translation OFF incurs zero overhead.
  void stopCapture() {
    _capturing = false;
    _parserBuffer.clear();
    _headerParsed = false;
    _needsResync = true;
    _queue.clear();
  }

  /// Updates the active [TranslationEpoch], resetting parser and codec config on source change.
  void updateEpoch(TranslationEpoch epoch) {
    final resetCodecConfig =
        epoch.sessionGeneration != _epoch.sessionGeneration ||
        epoch.sourceGeneration != _epoch.sourceGeneration ||
        epoch.audioTrackEpoch != _epoch.audioTrackEpoch;
    _resetForEpoch(epoch, resetParser: resetCodecConfig, clearAacConfig: resetCodecConfig);
  }

  void _resetForEpoch(TranslationEpoch epoch, {bool resetParser = false, bool clearAacConfig = false}) {
    _epoch = epoch;
    _anchor = null;
    _lastSourcePtsUs = null;
    _reportedUnsupportedInEpoch = false;
    _reportedMissingAscInEpoch = false;
    if (resetParser) {
      _parserBuffer.clear();
      _headerParsed = false;
      _needsResync = true;
    }
    if (clearAacConfig) {
      _aacSequenceHeader = null;
      _hasValidAacConfig = false;
    }
    _queue.clear();
  }

  /// Sets an explicit [TimelineAnchor] mapping FLV source PTS to normalized `MediaTimeUs`.
  void reanchor(TimelineAnchor anchor) {
    if (_closed) return;
    _anchor = anchor;
    _queue.offerAnchor(anchor);
  }

  /// Attaches passively to a broadcast/shared FLV byte stream.
  void attachFlvByteStream(Stream<List<int>> splicedFlvOutput) {
    if (_closed) return;
    unawaited(_tapSub?.cancel());
    _tapSub = splicedFlvOutput.listen(
      (chunk) {
        if (!_capturing || chunk.isEmpty || _closed) return;
        addFlvBytes(chunk is Uint8List ? chunk : Uint8List.fromList(chunk));
      },
      onError: (Object _) {},
      onDone: () {
        if (!_closed) unawaited(close());
      },
      cancelOnError: false,
    );
  }

  /// Feeds raw FLV container bytes from the FLV Splicer output synchronously.
  void addFlvBytes(Uint8List chunk) {
    if (_closed || !_capturing || chunk.isEmpty) return;
    _parserBuffer.append(chunk);

    if (!_headerParsed) {
      if (_parserBuffer.length < 13) return;
      final header = _parserBuffer.peek(9);
      if (header[0] == 0x46 && header[1] == 0x4C && header[2] == 0x56) {
        final dataOffset = (header[5] << 24) | (header[6] << 16) | (header[7] << 8) | header[8];
        final skipBytes = math.max<int>(9, dataOffset) + 4;
        if (_parserBuffer.length < skipBytes) return;
        _parserBuffer.consume(skipBytes);
        _headerParsed = true;
        _needsResync = false;
      } else if (_needsResync) {
        if (!_tryResyncFlvTag()) return;
      } else {
        _headerParsed = true;
      }
    }

    while (_capturing && _parserBuffer.length >= 11) {
      final tagHeader = _parserBuffer.peek(11);
      final rawType = tagHeader[0];
      final tagType = rawType & 0x1F;
      final dataSize = (tagHeader[1] << 16) | (tagHeader[2] << 8) | tagHeader[3];
      final streamId = (tagHeader[8] << 16) | (tagHeader[9] << 8) | tagHeader[10];

      if ((rawType & 0xE0) != 0 ||
          (tagType != 0x08 && tagType != 0x09 && tagType != 0x12) ||
          streamId != 0 ||
          dataSize > _maxPlausibleFlvTagBytes) {
        _headerParsed = false;
        _needsResync = true;
        _parserBuffer.consume(1);
        if (!_tryResyncFlvTag()) break;
        continue;
      }

      final totalTagBytes = 11 + dataSize + 4;
      if (_parserBuffer.length < totalTagBytes) break;

      final timestampLower = (tagHeader[4] << 16) | (tagHeader[5] << 8) | tagHeader[6];
      final timestampExt = tagHeader[7];
      final timestampMs = (timestampExt << 24) | timestampLower;

      _parserBuffer.consume(11);
      final payload = _parserBuffer.take(dataSize);
      final prevBytes = _parserBuffer.take(4);
      final prevTagSize = (prevBytes[0] << 24) | (prevBytes[1] << 16) | (prevBytes[2] << 8) | prevBytes[3];
      if (prevTagSize != 11 + dataSize) {
        _headerParsed = false;
        _needsResync = true;
        if (!_tryResyncFlvTag()) break;
        continue;
      }

      if (tagType == 0x08 && payload.isNotEmpty) {
        offerAudioTag(FlvAudioTag(timestampMs: timestampMs, payload: payload));
      }
    }
  }

  bool _tryResyncFlvTag() {
    final available = _parserBuffer.length;
    if (available < 15) return false;
    final buf = _parserBuffer.peek(available);
    final scanLimit = math.min<int>(available - 15, _maxResyncWindowBytes);

    for (var i = 0; i <= scanLimit; i++) {
      final rawType = buf[i];
      if ((rawType & 0xE0) != 0) continue;
      final tagType = rawType & 0x1F;
      if (tagType != 0x08 && tagType != 0x09 && tagType != 0x12) continue;
      if (buf[i + 8] != 0 || buf[i + 9] != 0 || buf[i + 10] != 0) continue;
      final dataSize = (buf[i + 1] << 16) | (buf[i + 2] << 8) | buf[i + 3];
      if (dataSize <= 0 || dataSize > _maxPlausibleFlvTagBytes) continue;
      final endOffset = i + 11 + dataSize + 4;
      if (endOffset > available) continue;
      final prevSize =
          (buf[i + 11 + dataSize] << 24) |
          (buf[i + 11 + dataSize + 1] << 16) |
          (buf[i + 11 + dataSize + 2] << 8) |
          buf[i + 11 + dataSize + 3];
      if (prevSize == 11 + dataSize) {
        if (i > 0) _parserBuffer.consume(i);
        _headerParsed = true;
        _needsResync = false;
        return true;
      }
    }

    if (available > _maxResyncWindowBytes) {
      _parserBuffer.consume(available - _maxResyncWindowBytes);
    }
    return false;
  }

  /// Directly offers a pre-parsed FLV audio tag from the FLV Splicer output.
  bool offerAudioTag(FlvAudioTag tag) {
    if (_closed || tag.payload.isEmpty) return false;

    final headerByte = tag.payload[0];
    final soundFormat = (headerByte >> 4) & 0x0F;
    // Always capture AAC AudioSpecificConfig even before capture starts so late-bound
    // or paused taps retain the stream's true sample rate, channels, and profile.
    if (soundFormat == 10 && tag.payload.length >= 2 && tag.payload[1] == 0) {
      if (tag.payload.length > 2) _parseAudioSpecificConfig(Uint8List.sublistView(tag.payload, 2));
      return false;
    }
    if (!_capturing) return false;
    final soundRateBits = (headerByte >> 2) & 0x03;
    final soundSizeBit = (headerByte >> 1) & 0x01;
    final soundTypeBit = headerByte & 0x01;

    final fallbackRate = switch (soundRateBits) {
      0 => 5512,
      1 => 11025,
      2 => 22050,
      _ => 44100,
    };
    final fallbackChannels = soundTypeBit == 1 ? 2 : 1;

    AudioFormat nativeFormat;
    Uint8List nativeBytes;
    int durationUs;

    if (soundFormat == 10) {
      if (tag.payload.length < 2) return false;
      final aacPacketType = tag.payload[1];
      if (aacPacketType == 0) {
        if (tag.payload.length > 2) _parseAudioSpecificConfig(Uint8List.sublistView(tag.payload, 2));
        return false;
      }
      if (aacPacketType != 1 || tag.payload.length <= 2) return false;
      if (requireAacSequenceHeader && !_hasValidAacConfig) {
        _droppedPreAscFrames++;
        if (_droppedPreAscFrames >= 10 && !_reportedMissingAscInEpoch) {
          _reportedMissingAscInEpoch = true;
          final tsUs = MediaTimeUs(tag.timestampMs * 1000);
          _queue.offerGap(
            AudioGap(
              epoch: _epoch,
              missedFromUs: tsUs,
              missedToUs: tsUs,
              droppedFrames: _droppedPreAscFrames,
              reason: 'missing_aac_config',
            ),
          );
        }
        return false;
      }
      _detectedEncoding = AudioEncoding.aac;
      final rawAac = Uint8List.sublistView(tag.payload, 2);
      nativeBytes = wrapAacWithAdts ? _prependAdtsHeader(rawAac) : rawAac;
      nativeFormat = AudioFormat(encoding: AudioEncoding.aac, sampleRate: _sampleRate, channels: _channels);
      durationUs = (1024 * 1000000) ~/ math.max<int>(8000, _sampleRate);
    } else if (soundFormat == 3 && soundSizeBit == 1) {
      _detectedEncoding = AudioEncoding.pcmS16le;
      _sampleRate = fallbackRate;
      _channels = fallbackChannels;
      nativeBytes = Uint8List.sublistView(tag.payload, 1);
      final bytesPerSampleFrame = 2 * _channels;
      if (nativeBytes.length < bytesPerSampleFrame || nativeBytes.length % bytesPerSampleFrame != 0) return false;
      nativeFormat = AudioFormat(encoding: AudioEncoding.pcmS16le, sampleRate: _sampleRate, channels: _channels);
      final bytesPerSec = 2 * _sampleRate * _channels;
      durationUs = bytesPerSec > 0 ? math.max<int>(1, (nativeBytes.length * 1000000) ~/ bytesPerSec) : 20000;
    } else {
      _unsupportedCodecCount++;
      if (!_reportedUnsupportedInEpoch) {
        _reportedUnsupportedInEpoch = true;
        final tsUs = MediaTimeUs(tag.timestampMs * 1000);
        _queue.offerGap(
          AudioGap(
            epoch: _epoch,
            missedFromUs: tsUs,
            missedToUs: tsUs,
            droppedFrames: 1,
            reason: 'unsupported_flv_audio_codec:${soundFormat}_size:${soundSizeBit == 1 ? 16 : 8}',
          ),
        );
      }
      return false;
    }

    if (nativeBytes.isEmpty) return false;

    var emittedFormat = nativeFormat;
    var emittedBytes = nativeBytes;
    if (pcmDecoder != null && nativeFormat != decodedPcmFormat) {
      Uint8List? decoded;
      try {
        decoded = pcmDecoder!(nativeBytes, nativeFormat, decodedPcmFormat);
      } on Object {
        final tsUs = MediaTimeUs(tag.timestampMs * 1000);
        _queue.offerGap(
          AudioGap(
            epoch: _epoch,
            missedFromUs: tsUs,
            missedToUs: MediaTimeUs(tsUs.us + durationUs),
            droppedFrames: 1,
            reason: 'flv_decoder_error',
          ),
        );
        return false;
      }
      if (decoded == null || decoded.isEmpty) return false;
      emittedBytes = decoded;
      emittedFormat = decodedPcmFormat;
      if (decodedPcmFormat.bytesPerSecond > 0) {
        durationUs = math.max<int>(1, (decoded.length * 1000000) ~/ decodedPcmFormat.bytesPerSecond);
      }
    }

    final sourcePtsUs = SourceTimeUs(tag.timestampMs * 1000);
    var discontinuity = tag.discontinuity;

    if (_anchor == null) {
      final initialAnchor = TimelineAnchor(
        epoch: _epoch,
        sourceTimeUs: sourcePtsUs,
        mediaTimeUs: MediaTimeUs(sourcePtsUs.us),
        monotonicTimeUs: MonotonicTimeUs(_monotonicClockUs()),
      );
      _anchor = initialAnchor;
      _queue.offerAnchor(initialAnchor);
    } else if (_lastSourcePtsUs != null) {
      final deltaUs = sourcePtsUs.us - _lastSourcePtsUs!;
      if (deltaUs < 0 || deltaUs > discontinuityJumpThresholdUs) {
        discontinuity = true;
        final prevMediaUs = _anchor!.mapSourceToMedia(SourceTimeUs(_lastSourcePtsUs!));
        final nextMediaUs = MediaTimeUs(prevMediaUs.us + durationUs);
        final refreshed = TimelineAnchor(
          epoch: _epoch,
          sourceTimeUs: sourcePtsUs,
          mediaTimeUs: nextMediaUs,
          monotonicTimeUs: MonotonicTimeUs(_monotonicClockUs()),
        );
        _anchor = refreshed;
        _queue.offerAnchor(refreshed);
      }
    }

    _lastSourcePtsUs = sourcePtsUs.us;
    final mediaStartUs = _anchor!.mapSourceToMedia(sourcePtsUs);
    final isAacOutput = emittedFormat.encoding == AudioEncoding.aac;
    return _queue.tryOffer(
      TimedAudioFrame(
        epoch: _epoch,
        sequence: ++_sequence,
        mediaStartUs: mediaStartUs,
        durationUs: durationUs,
        format: emittedFormat,
        data: emittedBytes,
        discontinuity: discontinuity,
        anchor: _anchor,
        audioSpecificConfig: isAacOutput ? _aacSequenceHeader : null,
        isRawAac: isAacOutput && !wrapAacWithAdts,
        audioObjectType: isAacOutput ? _aacAudioObjectType : 2,
      ),
    );
  }

  void _parseAudioSpecificConfig(Uint8List asc) {
    if (asc.length < 2) return;
    var aot = (asc[0] >> 3) & 0x1F;
    var bitOffset = 5;
    if (aot == 31) {
      if (asc.length < 3) return;
      final ext = ((asc[0] & 0x07) << 3) | ((asc[1] >> 5) & 0x07);
      aot = 32 + ext;
      bitOffset = 11;
    }
    if (aot <= 0 || aot > 42) return;

    int? readBits(int count) {
      if (bitOffset + count > asc.length * 8) return null;
      var val = 0;
      for (var i = 0; i < count; i++) {
        final byteIdx = bitOffset >> 3;
        final bitInByte = 7 - (bitOffset & 7);
        val = (val << 1) | ((asc[byteIdx] >> bitInByte) & 1);
        bitOffset++;
      }
      return val;
    }

    final freqIndex = readBits(4);
    if (freqIndex == null) return;
    int parsedRate;
    int parsedFreqIdx;
    if (freqIndex == 0x0F) {
      final explicitRate = readBits(24);
      if (explicitRate == null || explicitRate < 7350 || explicitRate > 96000) return;
      parsedRate = explicitRate;
      parsedFreqIdx = _aacSampleRates.indexOf(parsedRate).clamp(0, _aacSampleRates.length - 1);
    } else if (freqIndex >= 0 && freqIndex < _aacSampleRates.length) {
      parsedFreqIdx = freqIndex;
      parsedRate = _aacSampleRates[freqIndex];
    } else {
      return;
    }

    final channelConfig = readBits(4);
    if (channelConfig == null || channelConfig < 1 || channelConfig > 7) return;

    // Validate explicit HE-AAC / HE-AACv2 (AOT 5 / 29) extension fields when present.
    if (aot == 5 || aot == 29) {
      final extFreqIndex = readBits(4);
      if (extFreqIndex == null) return;
      if (extFreqIndex == 0x0F) {
        final extRate = readBits(24);
        if (extRate == null || extRate < 7350 || extRate > 96000) return;
      } else if (extFreqIndex >= _aacSampleRates.length) {
        return;
      }
      final baseAot = readBits(5);
      if (baseAot == null || baseAot <= 0) return;
    }

    _aacSequenceHeader = Uint8List.fromList(asc);
    _aacAudioObjectType = aot;
    _aacSampleRateIndex = parsedFreqIdx;
    _sampleRate = parsedRate;
    _channels = channelConfig == 7 ? 8 : channelConfig;
    _hasValidAacConfig = true;
    _reportedMissingAscInEpoch = false;
  }

  Uint8List _prependAdtsHeader(Uint8List rawAac) {
    final frameLength = rawAac.length + 7;
    final profile = (_aacAudioObjectType - 1).clamp(0, 3);
    final freqIdx = _aacSampleRateIndex.clamp(0, 12);
    final chanCfg = _channels.clamp(1, 7);

    final out = Uint8List(frameLength)
      ..[0] = 0xFF
      ..[1] = 0xF1
      ..[2] = ((profile & 0x03) << 6) | ((freqIdx & 0x0F) << 2) | ((chanCfg >> 2) & 0x01)
      ..[3] = ((chanCfg & 0x03) << 6) | ((frameLength >> 11) & 0x03)
      ..[4] = (frameLength >> 3) & 0xFF
      ..[5] = ((frameLength & 0x07) << 5) | 0x1F
      ..[6] = 0xFC
      ..setRange(7, frameLength, rawAac);
    return out;
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _capturing = false;
    _tapHost?.detachTap(this);
    await _tapSub?.cancel();
    _tapSub = null;
    _parserBuffer.clear();
    await _queue.close(epoch: _epoch, reason: 'flv_tap_closed');
  }
}
