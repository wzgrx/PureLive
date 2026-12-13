import CryptoKit
import Security
import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    let signIn = flutterViewController.registrar(forPlugin: "AstraAccountBrowser")
    signIn.register(SignInSurfaceFactory(flutterViewController.engine.binaryMessenger), withId: "astra/account")
    FlutterMethodChannel(name: "astra/vault", binaryMessenger: flutterViewController.engine.binaryMessenger)
      .setMethodCallHandler(DeviceVault.handle)

    FlutterMethodChannel(name: "astra/files", binaryMessenger: flutterViewController.engine.binaryMessenger)
      .setMethodCallHandler { call, result in
        guard call.method == "reveal", let path = call.arguments as? String,
              let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { result(FlutterMethodNotImplemented); return }
        let file = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        let base = directory.appendingPathComponent(Bundle.main.bundleIdentifier ?? "")
          .appendingPathComponent("astra-v1/updates").resolvingSymlinksInPath()
        guard file.path.hasPrefix(base.path + "/"), FileManager.default.fileExists(atPath: file.path)
        else { result(false); return }
        NSWorkspace.shared.activateFileViewerSelecting([file])
        result(true)
      }
    FlutterMethodChannel(name: "astra/appearance", binaryMessenger: flutterViewController.engine.binaryMessenger)
      .setMethodCallHandler { call, result in
        guard call.method == "accent" else { result(FlutterMethodNotImplemented); return }
        guard let color = NSColor.controlAccentColor.usingColorSpace(.sRGB) else { result(nil); return }
        let r = Int((color.redComponent * 255).rounded())
        let g = Int((color.greenComponent * 255).rounded())
        let b = Int((color.blueComponent * 255).rounded())
        result(0xff000000 | (r << 16) | (g << 8) | b)
      }
    super.awakeFromNib()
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
