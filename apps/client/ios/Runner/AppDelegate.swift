import CryptoKit
import Security
import Flutter
import UIKit
import AVFAudio
import AVFoundation
import MediaPlayer

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Keep other media sessions audible. The player owns activation.
    do {
      try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
    } catch {
      NSLog("Audio category unavailable")
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private let screenControls = ScreenControls()
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AstraRecording") {
      FlutterMethodChannel(name: "astra/recording", binaryMessenger: registrar.messenger())
        .setMethodCallHandler(RecordingExport.handle)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AstraControls") {
      FlutterMethodChannel(name: "astra/controls", binaryMessenger: registrar.messenger())
        .setMethodCallHandler(screenControls.handle)
    }
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AstraFiles") {
      FlutterMethodChannel(name: "astra/files", binaryMessenger: registrar.messenger())
        .setMethodCallHandler { call, result in
          guard call.method == "export", let path = call.arguments as? String,
                let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
          else { result(FlutterMethodNotImplemented); return }
          let file = URL(fileURLWithPath: path).resolvingSymlinksInPath()
          let root = base.appendingPathComponent("astra-v1/updates").resolvingSymlinksInPath()
          guard file.path.hasPrefix(root.path + "/"), file.pathExtension == "ipa",
                FileManager.default.fileExists(atPath: file.path),
                var presenter = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                  .first(where: { $0.activationState == .foregroundActive })?.windows
                  .first(where: { $0.isKeyWindow })?.rootViewController
          else { result(false); return }
          while let next = presenter.presentedViewController { presenter = next }
          guard !presenter.isBeingDismissed else { result(false); return }
          let sheet = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
          presenter.present(sheet, animated: true)
          result(true)
        }
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AstraAccountBrowser") {
      registrar.register(SignInSurfaceFactory(registrar.messenger()), withId: "astra/account")
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AstraVault") {
      FlutterMethodChannel(name: "astra/vault", binaryMessenger: registrar.messenger())
        .setMethodCallHandler(DeviceVault.handle)
    }
  }
}

private enum DeviceVault {
  private enum Fault: Error { case unavailable }
  private static let id = (Bundle.main.bundleIdentifier ?? "purelive.astra") + ".private.v1"
  private static func key(create: Bool) throws -> SymmetricKey {
    let lookup: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: id,
      kSecAttrAccount as String: "envelope",
    ]
    var query = lookup
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    query[kSecReturnData as String] = true
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    if status == errSecSuccess, let bytes = item as? Data, bytes.count == 32 {
      return SymmetricKey(data: bytes)
    }
    guard status == errSecItemNotFound && create else { throw Fault.unavailable }
    let newKey = SymmetricKey(size: .bits256)
    var insert = lookup
    insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    insert[kSecValueData as String] = newKey.withUnsafeBytes { Data($0) }
    let added = SecItemAdd(insert as CFDictionary, nil)
    if added == errSecDuplicateItem { return try key(create: false) }
    guard added == errSecSuccess else { throw Fault.unavailable }
    return newKey
  }

  static func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "seal" || call.method == "open" else {
      result(FlutterMethodNotImplemented)
      return
    }
    do {
      guard let args = call.arguments as? [String: Any],
            let purpose = args["binding"] as? FlutterStandardTypedData,
            let payload = args["data"] as? FlutterStandardTypedData,
            (1...4096).contains(purpose.data.count), payload.data.count <= 1114112 else {
        throw Fault.unavailable
      }
      let encode = call.method == "seal"
      let current = try key(create: encode)
      let output: Data
      if encode {
        let box = try AES.GCM.seal(payload.data, using: current, authenticating: purpose.data)
        guard let sealed = box.combined else { throw Fault.unavailable }
        output = sealed
      } else {
        let box = try AES.GCM.SealedBox(combined: payload.data)
        output = try AES.GCM.open(box, using: current, authenticating: purpose.data)
      }
      result(FlutterStandardTypedData(bytes: output))
    } catch {
      result(FlutterError(code: "vault", message: "Device storage unavailable", details: nil))
    }
  }
}

private final class ScreenControls: NSObject {
  private var previous: CGFloat?
  private var changed: CGFloat?
  private weak var screen: UIScreen?
  private var volumeView: MPVolumeView?

  override init() {
    super.init()
    NotificationCenter.default.addObserver(self, selector: #selector(reset),
        name: UIApplication.didEnterBackgroundNotification, object: nil)
  }

  private var window: UIWindow? {
    UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .first(where: { $0.activationState == .foregroundActive })?.windows
      .first(where: { $0.isKeyWindow })
  }

  @objc private func reset() {
    if let target = screen, let before = previous, let last = changed,
       abs(target.brightness - last) < 0.02 {
      target.brightness = before
    }
    previous = nil
    changed = nil
    screen = nil
    volumeView?.removeFromSuperview()
    volumeView = nil
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let raw = (call.arguments as? NSNumber)?.doubleValue
    let value = raw.flatMap { $0.isFinite ? min(1.0, max(0.0, $0)) : nil }
    switch call.method {
    case "reset":
      reset()
      result(nil)
    case "brightness":
      guard let target = window?.windowScene?.screen else { result(nil); return }
      if let value {
        if screen !== target { reset() }
        if previous == nil { previous = target.brightness }
        screen = target
        target.brightness = CGFloat(max(0.02, value))
        changed = target.brightness
      }
      result(Double(target.brightness))
    case "volume":
      guard let value else { result(Double(AVAudioSession.sharedInstance().outputVolume)); return }
      guard let active = window else { result(nil); return }
      if volumeView?.window !== active {
        volumeView?.removeFromSuperview()
        let view = MPVolumeView(frame: CGRect(x: -240, y: 0, width: 220, height: 44))
        view.accessibilityElementsHidden = true
        active.addSubview(view)
        view.layoutIfNeeded()
        volumeView = view
      }
      guard let slider = volumeView?.subviews.compactMap({ $0 as? UISlider }).first else {
        result(nil)
        return
      }
      slider.setValue(Float(value), animated: false)
      slider.sendActions(for: .valueChanged)
      slider.sendActions(for: .touchUpInside)
      result(Double(slider.value))
    case "battery":
      let device = UIDevice.current
      let wasMonitoring = device.isBatteryMonitoringEnabled
      device.isBatteryMonitoringEnabled = true
      let level = device.batteryLevel
      device.isBatteryMonitoringEnabled = wasMonitoring
      if level < 0 { result(nil) } else { result(Int((level * 100).rounded())) }
    default: result(FlutterMethodNotImplemented)
    }
  }
}

/// Local, lossless export for containers that AVFoundation can read. The
/// caller validates the result and moves the temporary file into the archive.
private enum RecordingExport {
  static func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "convert" else { result(FlutterMethodNotImplemented); return }
    let fm = FileManager.default
    guard let args = call.arguments as? [String:Any],
          let input = args["input"] as? String,
          let output = args["output"] as? String,
          let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
    else { result(FlutterError(code: "archive", message: "Missing file", details: nil)); return }
    let root = support.appendingPathComponent("astra-v1/recordings").resolvingSymlinksInPath()
    let from = URL(fileURLWithPath: input).standardizedFileURL.resolvingSymlinksInPath()
    let to = URL(fileURLWithPath: output).standardizedFileURL.resolvingSymlinksInPath()
    guard from.path.hasPrefix(root.path + "/"),
          to.deletingLastPathComponent().path == from.deletingLastPathComponent().path,
          to.pathExtension == "mp4", to.lastPathComponent.contains(".repack-"),
          fm.isReadableFile(atPath: from.path), !fm.fileExists(atPath: to.path)
    else { result(FlutterError(code: "archive", message: "Invalid recording path", details: nil)); return }
    let asset = AVURLAsset(url: from)
    guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough),
          session.supportedFileTypes.contains(.mp4)
    else { result(FlutterError(code: "format", message: "Unsupported container", details: nil)); return }
    session.outputURL = to
    session.outputFileType = .mp4
    session.shouldOptimizeForNetworkUse = true
    let cancel = DispatchWorkItem { [weak session] in session?.cancelExport() }
    DispatchQueue.main.asyncAfter(deadline: .now() + 900, execute: cancel)
    session.exportAsynchronously {
      let saved = session.status == .completed
      DispatchQueue.main.async {
        cancel.cancel()
        if saved { result(nil) }
        else { result(FlutterError(code: "mux", message: "Export failed", details: nil)) }
      }
    }
  }
}
