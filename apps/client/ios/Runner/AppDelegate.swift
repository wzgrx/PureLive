import CryptoKit
import Security
import Flutter
import UIKit
import AVFAudio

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

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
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
