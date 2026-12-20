import CryptoKit
import Security
import Cocoa
import Darwin
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var sharedDocuments: DesktopDocumentInbox?
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    let role = ProcessInfo.processInfo.environment["PURELIVE_ASTRA_WINDOW"]
    if role != "playback" && role != "display" {
      sharedDocuments = DesktopDocumentInbox(flutterViewController)
    }
    RegisterGeneratedPlugins(registry: flutterViewController)
    FlutterEventChannel(name: "astra/thermal", binaryMessenger: flutterViewController.engine.binaryMessenger)
      .setStreamHandler(ThermalEvents())
    FlutterMethodChannel(name: "astra/controls", binaryMessenger: flutterViewController.engine.binaryMessenger)
      .setMethodCallHandler { call, result in
        guard call.method == "availableModelBytes" else { result(FlutterMethodNotImplemented); return }
        result(availableModelBytes(call.arguments))
      }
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
    restoreTitleBar()
    let center = NotificationCenter.default
    for name in [NSWindow.didExitFullScreenNotification, NSWindow.didDeminiaturizeNotification,
                 NSWindow.didBecomeKeyNotification] {
      center.addObserver(self, selector: #selector(recoverControls(_:)), name: name, object: self)
    }
  }

  @objc private func recoverControls(_ notification: Notification) {
    // Let AppKit finish changing styleMask before checking the traffic lights.
    DispatchQueue.main.async { [weak self] in self?.restoreTitleBar() }
  }

  private func restoreTitleBar() {
    guard !styleMask.contains(.fullScreen), !isMiniaturized else { return }
    let required: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
    let normal = styleMask.union(required).subtracting(.fullSizeContentView)
    if styleMask != normal { styleMask = normal }
    if !isMovable { isMovable = true }
    // Keep the drag region above the Flutter view. Background dragging here
    // would intercept scrubbing, text selection and windowed player gestures.
    isMovableByWindowBackground = false
    titlebarAppearsTransparent = false
    titleVisibility = .visible
    for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
      standardWindowButton(kind)?.isHidden = false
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

// Finder grants access to a concrete URL, not a path supplied by Dart.
// Keep that grant until acknowledgement, expiry, or application exit.
private final class DesktopDocumentInbox: NSObject, FlutterAppLifecycleDelegate {
  private final class Entry {
    let id = UUID().uuidString
    let created = Date()
    let file: URL
    let scoped: Bool
    var size = 0
    var issue: String?
    var stamp: stat?
    var handle: FileHandle?
    init(_ url: URL) {
      file = url
      scoped = url.startAccessingSecurityScopedResource()
    }
    deinit {
      try? handle?.close()
      if scoped { file.stopAccessingSecurityScopedResource() }
    }
    func prepare() {
      let limit = ["xml", "gz", "json"].contains(file.pathExtension.lowercased()) ? 48 : 16
      do {
        let info = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true,
              let length = info.fileSize, length > 0 else { issue = "invalid"; return }
        guard length <= limit * 1024 * 1024 else { issue = "tooLarge"; return }
        size = length
        let fd = Darwin.open(file.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { issue = "unavailable"; return }
        let opened = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var identity = stat()
        guard fstat(fd, &identity) == 0, (identity.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
              identity.st_size == Int64(length) else { issue = "unavailable"; return }
        stamp = identity
        guard unchanged(opened) else { issue = "unavailable"; return }
        handle = opened
      } catch { issue = "unavailable" }
    }
    // The Finder URL can be replaced while the old descriptor remains
    // readable. Check both identities around every chunk, including the last.
    private func unchanged(_ stream: FileHandle) -> Bool {
      guard let stamp else { return false }
      var opened = stat(), current = stat()
      guard fstat(stream.fileDescriptor, &opened) == 0, lstat(file.path, &current) == 0 else { return false }
      return [opened, current].allSatisfy { value in
        value.st_dev == stamp.st_dev && value.st_ino == stamp.st_ino &&
        value.st_size == stamp.st_size &&
        value.st_mtimespec.tv_sec == stamp.st_mtimespec.tv_sec &&
        value.st_mtimespec.tv_nsec == stamp.st_mtimespec.tv_nsec
      }
    }
    func bytes(offset: Int, count: Int) throws -> Data? {
      guard issue == nil, let stream = handle, offset >= 0, count > 0,
            count <= 1024 * 1024, offset <= size - count else { return nil }
      guard unchanged(stream) else { return nil }
      try stream.seek(toOffset: UInt64(offset))
      var data = Data(capacity: count)
      while data.count < count {
        guard let part = try stream.read(upToCount: count - data.count), !part.isEmpty else { return nil }
        data.append(part)
      }
      return unchanged(stream) ? data : nil
    }
  }

  private let channel: FlutterMethodChannel
  private let io = DispatchQueue(label: "astra.desktop.shared-documents")
  private var items: [Entry] = []
  private var overflow: (id: String, created: Date)?

  init(_ controller: FlutterViewController) {
    channel = FlutterMethodChannel(name: "astra/intake", binaryMessenger: controller.engine.binaryMessenger)
    super.init()
    controller.registrar(forPlugin: "AstraDesktopDocuments").addApplicationDelegate(self)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let host = self, ["peek", "acknowledge", "readDocument"].contains(call.method)
        else { result(FlutterMethodNotImplemented); return }
      host.io.async {
        let response = host.receive(call)
        DispatchQueue.main.async { result(response) }
      }
    }
  }

  @objc(handleOpenURLs:)
  func handleOpenURLs(_ urls: [URL]) -> Bool {
    let formats: Set<String> = ["m3u", "m3u8", "txt", "xml", "gz", "json"]
    let files = urls.lazy.filter { $0.isFileURL && formats.contains($0.pathExtension.lowercased()) }
    let requests = Array(files.prefix(13))
    guard !requests.isEmpty else { return false }
    io.async {
      self.expire()
      for file in requests {
        guard self.items.count < 12 else {
          if self.overflow == nil { self.overflow = (UUID().uuidString, Date()) }
          break
        }
        let entry = Entry(file)
        entry.prepare()
        self.items.append(entry)
      }
      DispatchQueue.main.async { self.channel.invokeMethod("inboxReady", arguments: nil) }
      self.io.asyncAfter(deadline: .now() + 601) { [weak self] in self?.expire() }
    }
    if let delegate = NSApp.delegate as? AppDelegate {
      _ = delegate.applicationShouldHandleReopen(NSApp, hasVisibleWindows: NSApp.windows.contains { $0.isVisible })
    }
    return true
  }

  private func expire() {
    items.removeAll { -$0.created.timeIntervalSinceNow >= 600 }
    if let extra = overflow, -extra.created.timeIntervalSinceNow >= 600 { overflow = nil }
  }

  private func receive(_ call: FlutterMethodCall) -> Any? {
    expire()
    if call.method == "acknowledge" {
      guard let key = call.arguments as? String else { return false }
      if items.first?.id == key { items.removeFirst() }
      if overflow?.id == key { overflow = nil }
      return true
    }
    if call.method == "peek" {
      if let first = items.first {
        var result = ["id":first.id,"name":first.file.lastPathComponent,"size":String(first.size),
                      "created":String(Int64(first.created.timeIntervalSince1970 * 1000))]
        result["error"] = first.issue
        return result
      }
      if let extra = overflow {
        return ["id":extra.id,"name":"","size":"0","error":"full",
                "created":String(Int64(extra.created.timeIntervalSince1970 * 1000))]
      }
      return nil
    }
    guard let request = call.arguments as? [String:Any], let first = items.first,
          request["id"] as? String == first.id,
          let start = request["offset"] as? Int, let length = request["length"] as? Int,
          let bytes = try? first.bytes(offset: start, count: length) else {
      return FlutterError(code: "unavailable", message: nil, details: nil)
    }
    return FlutterStandardTypedData(bytes: bytes)
  }
}
