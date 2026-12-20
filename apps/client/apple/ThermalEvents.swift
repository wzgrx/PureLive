import Foundation
#if os(macOS)
import FlutterMacOS
#else
import Flutter
#endif

// Use the system's severity, not battery temperature or a device-specific
// threshold. Observe before the first sample to avoid a subscription gap.
final class ThermalEvents: NSObject, FlutterStreamHandler {
  private var observer: NSObjectProtocol?
  private var generation = 0

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    stop()
    let token = generation
    let process = ProcessInfo.processInfo
    _ = process.thermalState
    func publish() {
      switch process.thermalState {
      case .nominal: events("nominal")
      case .fair: events("fair")
      case .serious: events("serious")
      case .critical: events("critical")
      @unknown default: break
      }
    }
    observer = NotificationCenter.default.addObserver(
      forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main
    ) { [weak self] _ in
      guard self?.generation == token else { return }
      publish()
    }
    publish()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    stop()
    return nil
  }

  private func stop() {
    generation += 1
    if let observer { NotificationCenter.default.removeObserver(observer) }
    observer = nil
  }

  deinit { stop() }
}
