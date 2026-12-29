import AVFoundation
import FlutterMacOS
#if canImport(Speech) && compiler(>=6.2)
import Speech
#endif

@MainActor
enum AppleSpeechAnalyzerChannel {
  static func register(with messenger: FlutterBinaryMessenger) {
    let methods = FlutterMethodChannel(name: "pure_live/apple_speech_analyzer", binaryMessenger: messenger)
    #if canImport(Speech) && compiler(>=6.2)
    if #available(macOS 26.0, *) {
      let handler = SpeechHandler()
      FlutterEventChannel(name: "pure_live/apple_speech_analyzer_events", binaryMessenger: messenger)
        .setStreamHandler(handler)
      methods.setMethodCallHandler(handler.handle)
      return
    }
    #endif
    methods.setMethodCallHandler { call, result in
      if call.method == "isAvailable" {
        result(["available": false, "reason": "requires_os_26"])
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

#if canImport(Speech) && compiler(>=6.2)
@available(macOS 26.0, *)
@MainActor
private final class SpeechHandler: NSObject, @preconcurrency FlutterStreamHandler {
  private var session: Transcription?
  private var finishingId: Int?
  private var openingId: Int?
  private var openTask: Task<Void, Never>?
  private var cancelledOpeningIds: Set<Int> = []
  private var sink: FlutterEventSink?

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    let id = args["sessionId"] as? Int
    switch call.method {
    case "isAvailable":
      Task { @MainActor in
        if await supportedLocale(args) != nil {
          result(["available": true])
        } else {
          result(["available": false, "reason": "requires_os_26"])
        }
      }
    case "open":
      guard let id, openingId == nil, session == nil, finishingId == nil else {
        result(FlutterError(code: "busy", message: nil, details: nil))
        return
      }
      openingId = id
      openTask = Task { @MainActor in
        defer {
          if openingId == id {
            openingId = nil
            openTask = nil
          }
          cancelledOpeningIds.remove(id)
        }
        let locale = await supportedLocale(args)
        let cancelled = FlutterError(code: "cancelled", message: "session closed while opening", details: nil)
        if cancelledOpeningIds.contains(id) {
          result(cancelled)
          return
        }
        guard let locale else {
          result(FlutterError(code: "unavailable", message: nil, details: nil))
          return
        }
        do {
          let created = try await Transcription(id: id, locale: locale) { [weak self] event in
            guard let self, !self.cancelledOpeningIds.contains(id),
              self.session?.id == id || self.finishingId == id else { return }
            self.sink?(event)
          }
          if cancelledOpeningIds.contains(id) {
            finishingId = id
            defer { if finishingId == id { finishingId = nil } }
            try? await created.finish()
            result(cancelled)
            return
          }
          session = created
          result(nil)
        } catch {
          if cancelledOpeningIds.contains(id) {
            result(cancelled)
          } else {
            result(FlutterError(code: "speech_analyzer", message: error.localizedDescription, details: nil))
          }
        }
      }
    case "feedPcm":
      guard let session, session.id == id, let pcm = args["pcm"] as? FlutterStandardTypedData else {
        result(FlutterError(code: "invalid_input", message: nil, details: nil))
        return
      }
      do {
        try session.feed(
          pcm.data, startUs: args["startUs"] as? Int64 ?? 0,
          discontinuity: args["discontinuity"] as? Bool ?? false
        )
        result(nil)
      } catch {
        result(FlutterError(code: "speech_analyzer", message: error.localizedDescription, details: nil))
      }
    case "finish", "close":
      if let id, openingId == id {
        cancelledOpeningIds.insert(id)
        let pendingOpen = openTask
        Task { @MainActor in
          await pendingOpen?.value
          if call.method == "finish" { sink?(FlutterEndOfEventStream) }
          result(nil)
        }
      } else if let active = session, active.id == id {
        self.session = nil
        finishingId = id
        Task { @MainActor in
          defer { if finishingId == id { finishingId = nil } }
          do {
            try await active.finish()
            if call.method == "finish" { sink?(FlutterEndOfEventStream) }
            result(nil)
          } catch {
            result(FlutterError(code: "speech_analyzer", message: error.localizedDescription, details: nil))
          }
        }
      } else {
        result(nil)
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func supportedLocale(_ args: [String: Any]) async -> Locale? {
    guard SpeechTranscriber.isAvailable else { return nil }
    let code = args["locale"] as? String ?? "auto"
    let requested = code == "auto" ? Locale.current : Locale(identifier: code)
    return await SpeechTranscriber.supportedLocale(equivalentTo: requested)
  }
}

@available(macOS 26.0, *)
@MainActor
private final class Transcription {
  let id: Int
  private let analyzer: SpeechAnalyzer
  private let converter: AVAudioConverter
  private let input: AsyncStream<AnalyzerInput>.Continuation
  private var results: Task<Void, Never>?
  private var origins: [(sampleOffsetUs: Int64, originUs: Int64)] = []
  private var fedSamples: Int64 = 0

  private func originFor(sampleOffsetUs: Int64) -> Int64? {
    var chosen = origins.first?.originUs
    for entry in origins where entry.sampleOffsetUs <= sampleOffsetUs {
      chosen = entry.originUs
    }
    return chosen
  }

  init(id: Int, locale: Locale, emit: @escaping FlutterEventSink) async throws {
    self.id = id
    let transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
    if let assets = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
      try await assets.downloadAndInstall()
    }
    guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]),
      let pcm = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: false),
      let converter = AVAudioConverter(from: pcm, to: format)
    else { throw CocoaError(.formatting) }
    self.converter = converter
    converter.primeMethod = .none
    analyzer = SpeechAnalyzer(modules: [transcriber])
    let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
    input = continuation
    try await analyzer.start(inputSequence: stream)
    results = Task { [weak self] in
      do {
        for try await item in transcriber.results {
          let relStart = CMTimeConvertScale(item.range.start, timescale: 1_000_000, method: .default).value
          let relEnd = CMTimeConvertScale(item.range.end, timescale: 1_000_000, method: .default).value
          guard let origin = self?.originFor(sampleOffsetUs: relStart) else { continue }
          let start = origin + relStart
          let end = origin + relEnd
          emit([
            "sessionId": id, "type": item.isFinal ? "final" : "partial",
            "text": String(item.text.characters), "startUs": start, "endUs": max(start + 1, end),
          ])
        }
      } catch {
        emit(FlutterError(code: "transcription", message: error.localizedDescription, details: nil))
      }
    }
  }

  func feed(_ bytes: Data, startUs: Int64, discontinuity: Bool) throws {
    let frames = AVAudioFrameCount(bytes.count / 2)
    guard frames > 0, bytes.count.isMultiple(of: 2),
      let pcm = AVAudioPCMBuffer(pcmFormat: converter.inputFormat, frameCapacity: frames),
      let samples = pcm.int16ChannelData?[0]
    else { throw CocoaError(.fileReadCorruptFile) }
    pcm.frameLength = frames
    bytes.copyBytes(to: UnsafeMutableRawBufferPointer(start: samples, count: bytes.count))

    let format = converter.outputFormat
    let capacity = AVAudioFrameCount(ceil(Double(frames) * format.sampleRate / 16000))
    guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else {
      throw CocoaError(.formatting)
    }
    // The synchronous converter may request the same input more than once.
    nonisolated(unsafe) var pending: AVAudioPCMBuffer? = pcm
    var error: NSError?
    let status = converter.convert(to: output, error: &error) { _, state in
      state.pointee = pending == nil ? .noDataNow : .haveData
      defer { pending = nil }
      return pending
    }
    if let error { throw error }
    if status == .error { throw CocoaError(.formatting) }
    if origins.isEmpty || discontinuity {
      let offsetUs = fedSamples * 1_000_000 / 16_000
      origins.append((sampleOffsetUs: offsetUs, originUs: startUs - offsetUs))
      if origins.count > 32 { origins.removeFirst(origins.count - 32) }
    }
    fedSamples += Int64(frames)
    if output.frameLength > 0 { input.yield(AnalyzerInput(buffer: output)) }
  }

  func finish() async throws {
    input.finish()
    defer { results?.cancel() }
    try await analyzer.finalizeAndFinishThroughEndOfInput()
    await results?.value
  }
}
#endif
