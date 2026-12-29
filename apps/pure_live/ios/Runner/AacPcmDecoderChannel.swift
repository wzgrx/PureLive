import AudioToolbox
import Flutter
import Foundation

/// One queue owns both the decoder and the session timeline, including recovery.
final class AacPcmDecoderChannel {
  private let queue = DispatchQueue(label: "pure_live.aac_pcm_decoder", qos: .userInitiated)
  private var highestSessionId: Int64 = 0
  private var activeSessionId: Int64 = 0
  private var converter: AudioConverterRef?
  private var format = Format()
  private var inputChannels: UInt32 = 0
  private var pcmBuffer = [Float](repeating: 0, count: 4096)
  private var pending = Data()
  private var samples: Int64 = 0
  private var previousInput: Float?
  private var previousOutput: Float = 0
  private static let alpha = Float(exp(-2 * Double.pi * 80 / 16_000))
  private static let rates = [
    96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350,
  ]

  private struct Format: Equatable {
    var rate = 48000
    var channels = 2
    var objectType = 2
    var asc: Data?

    mutating func apply(_ args: [String: Any]) {
      let previous = self
      if let sr = args["sampleRate"] as? Int, sr > 0 { rate = sr }
      if let ch = args["channels"] as? Int, ch > 0 { channels = ch }
      if let aot = args["audioObjectType"] as? Int, aot > 0 { objectType = aot }
      if let data = args["asc"] as? FlutterStandardTypedData {
        asc = data.data
      } else if self != previous {
        asc = nil
      }
    }

    var cookie: Data? {
      if let asc { return asc }
      guard let index = AacPcmDecoderChannel.rates.firstIndex(of: rate),
        (1...4).contains(objectType) else { return nil }
      let channelConfig = channels == 8 ? 7 : channels
      let bits = (objectType << 11) | (index << 7) | (channelConfig << 3)
      return Data([UInt8(bits >> 8), UInt8(bits & 255)])
    }
  }

  private struct DecodeOutcome {
    var pcm = Data()
    var firstOutputPtsUs: Int64 = -1
    var droppedFrames = 0
    var discontinuity = false

    func map(owned: Bool) -> [String: Any] {
      [
        "pcm": FlutterStandardTypedData(bytes: pcm),
        "firstOutputPtsUs": firstOutputPtsUs,
        "droppedFrames": droppedFrames,
        "outputSampleRate": 16000,
        "outputChannels": 1,
        "discontinuity": discontinuity || droppedFrames > 0,
        "owned": owned,
      ]
    }
  }

  deinit {
    disposeConverter()
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    queue.async {
      let response = self.perform(call.method, call.arguments as? [String: Any] ?? [:])
      DispatchQueue.main.async { result(response) }
    }
  }

  private func perform(_ method: String, _ args: [String: Any]) -> Any {
    let sessionId = args["sessionId"] as? Int64 ?? 0
    let owned = sessionId > 0 && sessionId == activeSessionId
    switch method {
    case "open", "recover":
      if method == "open" {
        guard sessionId > 0, sessionId > highestSessionId else { return false }
        highestSessionId = sessionId
        activeSessionId = sessionId
      } else if !owned {
        return false
      }
      disposeConverter()
      resetTimeline()
      format = Format()
      format.apply(args)
      // Without an ASC, the first ADTS header supplies the definitive format.
      return format.asc == nil || configure(format)
    case "decode", "decodeWithMeta", "flush":
      var outcome = DecodeOutcome()
      if owned {
        if method == "flush" {
          if !pending.isEmpty { outcome.droppedFrames += 1 }
          if converter != nil && !convert(Data(), into: &outcome) { outcome.droppedFrames += 1 }
          if !reset() { outcome.discontinuity = true }
        } else if let bytes = (args["bytes"] as? FlutterStandardTypedData)?.data, !bytes.isEmpty {
          if args["rawFrame"] as? Bool == true {
            if !pending.isEmpty {
              pending.removeAll()
              outcome.droppedFrames += 1
            }
            var next = format
            next.apply(args)
            decode(bytes, as: next, into: &outcome)
          } else {
            decodeAdts(bytes, asc: (args["asc"] as? FlutterStandardTypedData)?.data, into: &outcome)
          }
        }
      }
      if method == "decode" { return FlutterStandardTypedData(bytes: outcome.pcm) }
      return outcome.map(owned: owned)
    case "reset":
      return owned && reset()
    case "close":
      guard owned else { return false }
      disposeConverter()
      resetTimeline()
      format = Format()
      activeSessionId = 0
      return true
    default:
      return FlutterMethodNotImplemented
    }
  }

  private func resetTimeline() {
    pending.removeAll()
    samples = 0
    previousInput = nil
    previousOutput = 0
  }

  private func reset() -> Bool {
    resetTimeline()
    if let converter, AudioConverterReset(converter) != noErr {
      disposeConverter()
      return false
    }
    return true
  }

  private func disposeConverter() {
    if let converter { AudioConverterDispose(converter) }
    converter = nil
    previousInput = nil
    previousOutput = 0
  }

  private func configure(_ next: Format) -> Bool {
    guard (1...6).contains(next.channels) || next.channels == 8,
      (7350...192000).contains(next.rate), let cookie = next.cookie,
      cookie.count >= 2, let size = UInt32(exactly: cookie.count)
    else { return false }

    var input = AudioStreamBasicDescription()
    input.mFormatID = kAudioFormatMPEG4AAC
    input.mSampleRate = Double(next.rate)
    input.mChannelsPerFrame = UInt32(next.channels)
    input.mFramesPerPacket = 1024
    let aot = cookie[0] >> 3
    let frequencyIndex = (cookie[0] & 7) << 1 | cookie[1] >> 7
    if aot == 5 || aot == 29 {
      // Explicit SBR/PS carries the extension (decoded) rate after channelConfiguration.
      let offset = frequencyIndex == 15 ? 4 : 1
      guard cookie.count > offset + 1 else { return false }
      let index = Int((cookie[offset] & 7) << 1 | cookie[offset + 1] >> 7)
      guard Self.rates.indices.contains(index) else { return false }
      input.mFormatID = aot == 5 ? kAudioFormatMPEG4AAC_HE : kAudioFormatMPEG4AAC_HE_V2
      input.mSampleRate = Double(Self.rates[index])
      input.mFramesPerPacket = 2048
      if aot == 29 { input.mChannelsPerFrame = 2 }
    } else if frequencyIndex != 15 && cookie[1] & 4 != 0 {
      input.mFramesPerPacket = 960
    }
    var output = AudioStreamBasicDescription(
      mSampleRate: 16000, mFormatID: kAudioFormatLinearPCM,
      mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
      mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4,
      mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0)
    var created: AudioConverterRef?
    guard AudioConverterNew(&input, &output, &created) == noErr, let created else { return false }
    let status = cookie.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> OSStatus in
      guard let base = bytes.baseAddress else { return kAudioConverterErr_InvalidInputSize }
      return AudioConverterSetProperty(created, kAudioConverterDecompressionMagicCookie, size, base)
    }
    guard status == noErr else {
      AudioConverterDispose(created)
      return false
    }
    inputChannels = input.mChannelsPerFrame
    converter = created
    format = next
    return true
  }

  private func decodeAdts(_ bytes: Data, asc: Data?, into outcome: inout DecodeOutcome) {
    pending.append(bytes)
    var i = pending.startIndex
    while i < pending.endIndex {
      guard pending[i] == 0xff else {
        i += 1
        continue
      }
      guard i + 7 <= pending.endIndex else { break }
      let b1 = pending[i + 1]
      guard b1 & 0xf6 == 0xf0 else {
        i += 1
        continue
      }
      let b2 = Int(pending[i + 2])
      let b3 = Int(pending[i + 3])
      let index = (b2 >> 2) & 15
      let channelConfig = ((b2 & 1) << 2) | (b3 >> 6)
      let header = b1 & 1 == 1 ? 7 : 9
      let length = ((b3 & 3) << 11) | (Int(pending[i + 4]) << 3) | Int(pending[i + 5] >> 5)
      guard Self.rates.indices.contains(index), length > header else {
        outcome.droppedFrames += 1
        i += 1
        continue
      }
      guard i + length <= pending.endIndex else { break }
      // Multiple raw blocks require separate packet boundaries and CRC handling.
      guard pending[i + 6] & 3 == 0 else {
        outcome.droppedFrames += 1
        i += length
        continue
      }
      let channels = channelConfig == 0 ? format.channels : (channelConfig == 7 ? 8 : channelConfig)
      let rate = Self.rates[index]
      let profile = (b2 >> 6) + 1
      let unchanged = rate == format.rate && channels == format.channels && profile == format.objectType
      let next = Format(rate: rate, channels: channels, objectType: profile, asc: asc ?? (unchanged ? format.asc : nil))
      decode(pending[(i + header)..<(i + length)], as: next, into: &outcome)
      i += length
    }
    pending = Data(pending[i...])
  }

  private func decode(_ bytes: Data, as next: Format, into outcome: inout DecodeOutcome) {
    if converter == nil || next != format {
      if converter != nil {
        outcome.discontinuity = true
        disposeConverter()
      }
      guard configure(next) else {
        outcome.droppedFrames += 1
        return
      }
    }
    if !convert(bytes, into: &outcome) { outcome.droppedFrames += 1 }
  }

  // A temporary input shortage must not signal end of stream to the resampler.
  private static let needInput: OSStatus = 0x6e656564 // 'need'
  private struct Input {
    let buffer: AudioBuffer
    let description: UnsafeMutablePointer<AudioStreamPacketDescription>
    var sent = false
  }

  private static let provideInput: AudioConverterComplexInputDataProc = { _, count, data, descriptions, context in
    count.pointee = 0
    guard let context else { return kAudioConverterErr_InvalidInputSize }
    let input = context.assumingMemoryBound(to: Input.self)
    if input.pointee.sent || input.pointee.buffer.mDataByteSize == 0 {
      data.pointee.mBuffers.mDataByteSize = 0
      return input.pointee.sent ? AacPcmDecoderChannel.needInput : noErr
    }
    input.pointee.sent = true
    data.pointee.mNumberBuffers = 1
    data.pointee.mBuffers = input.pointee.buffer
    descriptions?.pointee = input.pointee.description
    count.pointee = 1
    return noErr
  }

  private func convert(_ bytes: Data, into outcome: inout DecodeOutcome) -> Bool {
    guard let converter, let size = UInt32(exactly: bytes.count) else { return false }
    var packet = AudioStreamPacketDescription(mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: size)
    // Keep both pointers live until the converter requests another packet or is disposed.
    return bytes.withUnsafeBytes { (source: UnsafeRawBufferPointer) in
      withUnsafeMutablePointer(to: &packet) { description in
        let buffer = AudioBuffer(mNumberChannels: inputChannels, mDataByteSize: size,
          mData: UnsafeMutableRawPointer(mutating: source.baseAddress))
        var input = Input(buffer: buffer, description: description)
        return fill(converter, input: &input, into: &outcome)
      }
    }
  }

  private func fill(_ converter: AudioConverterRef, input: inout Input, into outcome: inout DecodeOutcome) -> Bool {
    let draining = input.buffer.mDataByteSize == 0
    while true {
      var frames = UInt32(pcmBuffer.count)
      let status = pcmBuffer.withUnsafeMutableBytes { output -> OSStatus in
        let buffer = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(output.count), mData: output.baseAddress)
        var list = AudioBufferList(mNumberBuffers: 1, mBuffers: buffer)
        return AudioConverterFillComplexBuffer(converter, Self.provideInput, &input, &frames, &list, nil)
      }
      guard status == noErr || status == Self.needInput else {
        disposeConverter()
        return false
      }
      if frames > 0 {
        if outcome.pcm.isEmpty { outcome.firstOutputPtsUs = samples * 1_000_000 / 16_000 }
        for i in 0..<Int(frames) {
          let x = pcmBuffer[i]
          previousOutput = Self.alpha * (previousOutput + x - (previousInput ?? x))
          previousInput = x
          pcmBuffer[i] = previousOutput
        }
        samples += Int64(frames)
        pcmBuffer.withUnsafeBytes { outcome.pcm.append(contentsOf: $0.prefix(Int(frames) * 4)) }
      }
      if status == Self.needInput { return true }
      if frames == 0 {
        if draining { return true }
        disposeConverter()
        return false
      }
    }
  }
}
