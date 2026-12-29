import Flutter
import NaturalLanguage
#if canImport(Translation) && compiler(>=6.0)
import SwiftUI
@preconcurrency import Translation
import UIKit
#endif

@MainActor
enum AppleTranslationChannel {
  static func register(with messenger: FlutterBinaryMessenger) {
    let methods = FlutterMethodChannel(name: "pure_live/apple_translation", binaryMessenger: messenger)
    #if canImport(Translation) && compiler(>=6.0)
    if #available(iOS 18.0, *) {
      let handler = TranslationHandler()
      methods.setMethodCallHandler(handler.handle)
      return
    }
    #endif
    methods.setMethodCallHandler { call, result in
      switch call.method {
      case "isSupported":
        result(false)
      case "checkAvailability":
        result(["status": "unavailable"])
      case "releaseSessions":
        result(nil)
      case "translate", "translateBatch":
        result(FlutterError(code: "unavailable", message: "Apple Translation requires iOS 18.0+", details: nil))
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

#if canImport(Translation) && compiler(>=6.0)
@available(iOS 18.0, *)
@MainActor
private final class TranslationHandler {
  private var sessions: [String: TranslationSession] = [:]
  private var order: [String] = []
  private var workers: [String: Worker] = [:]
  private var generation = 0

  @MainActor
  private final class Worker {
    typealias Job = @MainActor (TranslationSession) async -> Void

    let host = UIHostingController(rootView: AnyView(EmptyView()))
    let queue = AsyncStream<Job>.makeStream()
    var startup: Task<Void, Never>?
    var pending: [UUID: () -> Void] = [:]

    func submit<Value: Sendable>(
      _ operation: @escaping @MainActor (TranslationSession) async throws -> Value
    ) async throws -> Value {
      try await withCheckedThrowingContinuation { continuation in
        let id = UUID()
        pending[id] = { continuation.resume(throwing: Failure.unavailable) }
        let job: Job = { [weak self] session in
          guard self?.pending[id] != nil else { return }
          let result: Result<Value, Error>
          do {
            result = .success(try await operation(session))
          } catch {
            result = .failure(error)
          }
          // Removal may already have resumed this caller while translation was in flight.
          if self?.pending.removeValue(forKey: id) != nil {
            continuation.resume(with: result)
          }
        }
        if case .terminated = queue.continuation.yield(job) {
          pending.removeValue(forKey: id)?()
        }
      }
    }
  }

  private enum Failure: String, Error {
    case invalidInput = "invalid_input"
    case unsupported = "unsupported_language"
    case missingModel = "model_not_downloaded"
    case unavailable
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    Task { @MainActor in
      do {
        switch call.method {
        case "isSupported":
          result(true)
        case "releaseSessions":
          generation += 1
          for key in order { remove(key) }
          result(nil)
        case "checkAvailability", "translate", "translateBatch":
          let from = normalize(args["from"] as? String ?? "auto")
          let to = normalize(args["to"] as? String ?? "")
          guard !to.isEmpty, to != "auto" else { throw Failure.invalidInput }
          if call.method == "checkAvailability" {
            let status = await availability(from: from, to: to)
            result(["status": status])
            return
          }
          let start = DispatchTime.now().uptimeNanoseconds
          let elapsed = { Int((DispatchTime.now().uptimeNanoseconds - start) / 1_000_000) }
          if call.method == "translate" {
            guard let text = args["text"] as? String else { throw Failure.invalidInput }
            let source = resolve(from, text: text, target: to)
            var output = text
            if source != to {
              output = try await withSession(for: source, to: to, generation: generation) { session in
                try await session.translate(text).targetText
              }
            }
            result(["text": output, "sourceLang": source, "latencyMs": elapsed(), "sameLanguage": source == to])
          } else {
            guard let items = args["items"] as? [[String: String]] else { throw Failure.invalidInput }
            let replies = try await translateBatch(items, from: from, to: to, generation: generation)
            result(["items": replies, "latencyMs": elapsed()])
          }
        default:
          result(FlutterMethodNotImplemented)
        }
      } catch let failure as Failure {
        result(FlutterError(code: failure.rawValue, message: "Apple Translation: \(failure.rawValue)", details: nil))
      } catch {
        result(FlutterError(code: "translation_failed", message: error.localizedDescription, details: nil))
      }
    }
  }

  private func normalize(_ tag: String) -> String {
    let parts = tag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      .split(whereSeparator: { $0 == "-" || $0 == "_" })
    guard let base = parts.first else { return "" }
    guard base == "zh" else { return String(base) }
    if parts.contains("hans") { return "zh-Hans" }
    return parts.contains(where: { ["hant", "tw", "hk", "mo"].contains(String($0)) }) ? "zh-Hant" : "zh-Hans"
  }

  private func resolve(_ from: String, text: String, target: String) -> String {
    guard from == "auto" || from.isEmpty else { return from }
    let recognizer = NLLanguageRecognizer()
    recognizer.processString(text)
    return normalize(recognizer.dominantLanguage?.rawValue ?? (target == "en" ? "ja" : "en"))
  }

  private func availability(from: String, to: String) async -> String {
    let auto = from == "auto" || from.isEmpty
    let sources = auto ? ["en", "ja", "ko", "zh-Hans", "es"] : [from]
    let target = Locale.Language(identifier: to)
    var status = "unsupported"
    for source in sources {
      let language = Locale.Language(identifier: source)
      if auto && language.languageCode == target.languageCode { continue }
      switch await LanguageAvailability().status(from: language, to: target) {
      case .installed: return "installed"
      case .supported: status = "supported"
      case .unsupported: continue
      @unknown default: continue
      }
    }
    return status
  }

  private func translateBatch(
    _ items: [[String: String]], from: String, to: String, generation: Int
  ) async throws -> [[String: Any]] {
    var replies: [[String: Any]] = []
    var groups: [String: [(Int, TranslationSession.Request)]] = [:]
    for (index, item) in items.enumerated() {
      guard let id = item["id"], let text = item["text"] else { throw Failure.invalidInput }
      let source = resolve(from, text: text, target: to)
      replies.append(["id": id, "text": text, "sourceLang": source, "sameLanguage": source == to])
      if source != to {
        let request = TranslationSession.Request(sourceText: text, clientIdentifier: id)
        groups[source, default: []].append((index, request))
      }
    }
    for (source, group) in groups {
      // translations(from:) preserves request order within each language group.
      let responses = try await withSession(for: source, to: to, generation: generation) { session in
        try await session.translations(from: group.map { $0.1 }).map { $0.targetText }
      }
      guard responses.count == group.count else { throw Failure.unavailable }
      for (entry, response) in zip(group, responses) {
        replies[entry.0]["text"] = response
      }
    }
    return replies
  }

  private func withSession<Value: Sendable>(
    for source: String, to target: String, generation: Int,
    _ operation: @escaping @MainActor (TranslationSession) async throws -> Value
  ) async throws -> Value {
    let srcLang = Locale.Language(identifier: source)
    let tgtLang = Locale.Language(identifier: target)
    switch await LanguageAvailability().status(from: srcLang, to: tgtLang) {
    case .unsupported: throw Failure.unsupported
    case .supported: throw Failure.missingModel
    case .installed: break
    @unknown default: throw Failure.unavailable
    }
    guard generation == self.generation else { throw Failure.unavailable }
    let key = "\(source)->\(target)"
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      if let cached = sessions[key] { return try await operation(cached) }
      if order.count == 4 { remove(order[0]) }
      order.append(key)
      let session = TranslationSession(installedSource: srcLang, target: tgtLang)
      sessions[key] = session
      return try await operation(session)
    }
    #endif
    if workers[key] == nil { try attach(key, source: srcLang, target: tgtLang) }
    guard let worker = workers[key] else { throw Failure.unavailable }
    return try await worker.submit(operation)
  }

  private func attach(_ key: String, source: Locale.Language, target: Locale.Language) throws {
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .first { $0.activationState == .foregroundActive && $0.keyWindow != nil }
    guard let parent = scene?.keyWindow?.rootViewController else { throw Failure.unavailable }
    if order.count == 4 { remove(order[0]) }
    order.append(key)
    let worker = Worker()
    workers[key] = worker
    let stop: @MainActor () -> Void = { [weak self, weak worker] in
      guard let self, let worker, self.workers[key] === worker else { return }
      self.remove(key)
    }
    let startup = Task { @MainActor in
      do { try await Task.sleep(for: .seconds(5)) } catch { return }
      stop()
    }
    worker.startup = startup
    let host = worker.host
    let stream = worker.queue.stream
    host.rootView = AnyView(
      Color.clear
        .translationTask(source: source, target: target) { session in
          startup.cancel()
          // SwiftUI invalidates the session as soon as this closure exits.
          for await job in stream {
            await job(session)
          }
          await MainActor.run { stop() }
        }
        .onDisappear { stop() }
    )
    parent.addChild(host)
    host.view.backgroundColor = .clear
    host.view.isUserInteractionEnabled = false
    host.view.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
    parent.view.addSubview(host.view)
    host.didMove(toParent: parent)
  }

  private func remove(_ key: String) {
    order.removeAll { $0 == key }
    sessions.removeValue(forKey: key)
    guard let worker = workers.removeValue(forKey: key) else { return }
    worker.startup?.cancel()
    worker.queue.continuation.finish()
    for fail in worker.pending.values { fail() }
    worker.pending.removeAll()
    let host = worker.host
    host.willMove(toParent: nil)
    host.view.removeFromSuperview()
    host.removeFromParent()
  }
}
#endif
