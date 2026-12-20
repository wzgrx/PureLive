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
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // A confirmed receipt from the retiring engine finishes before the
  // next engine peeks. Do not let two worker queues race the same head.
  private let inboxQueue = DispatchQueue(label: "astra.room-share")
  private var intake: FlutterMethodChannel?
  private var nextEntry: String?
  private var shareReady = false
  private var launchShares: [String] = []

  // Handle links issued by older share extensions without requiring an
  // App Group. The new extension's durable peek/ack inbox stays separate.
  func receiveShare(_ url: URL) -> Bool {
    guard url.scheme?.lowercased() == "purelive-share", url.host?.lowercased() == "share",
          url.user == nil, url.password == nil, url.port == nil, url.fragment == nil else { return false }
    let text = url.absoluteString
    guard text.utf16.count <= 16384 else { return false }
    if shareReady, let channel = intake {
      channel.invokeMethod("share", arguments: text)
    } else if launchShares.count < 12 && !launchShares.contains(text) {
      launchShares.append(text)
    }
    return true
  }

  func homeAction(_ item: UIApplicationShortcutItem) -> Bool {
    guard item.type.hasPrefix("purelive.") else { return false }
    let key = String(item.type.dropFirst("purelive.".count))
    guard key == "search" || key == "records" ||
            key.range(of: "^room[.][a-f0-9]{24}$", options: .regularExpression) != nil else { return false }
    nextEntry = key
    intake?.invokeMethod("shortcutReady", arguments: nil)
    return true
  }

  private func shortcuts(_ rows: [[String:String]], labels: [String:String]) {
    var items = [UIApplicationShortcutItem]()
    for row in rows.prefix(2) {
      guard let id = row["id"], let title = row["title"], !title.isEmpty else { continue }
      items.append(UIApplicationShortcutItem(type: "purelive." + id, localizedTitle: title,
        localizedSubtitle: labels["recent"] ?? "最近观看", icon: UIApplicationShortcutIcon(type: .time), userInfo: nil))
    }
    items.append(UIApplicationShortcutItem(type: "purelive.search", localizedTitle: labels["search"] ?? "搜索直播",
        localizedSubtitle: nil, icon: UIApplicationShortcutIcon(type: .search), userInfo: nil))
    items.append(UIApplicationShortcutItem(type: "purelive.records", localizedTitle: labels["records"] ?? "录制中心",
        localizedSubtitle: nil, icon: UIApplicationShortcutIcon(type: .captureVideo), userInfo: nil))
    UIApplication.shared.shortcutItems = items
  }

  private var commandBridge: FlutterMethodChannel?
  private var keyboardRows = [[String: String]]()
  private var keyboardSession = UUID().uuidString
  private let commands = [
    "find": "f", "preferences": ",", "link": "l", "history": "y",
    "follows": "1", "popular": "2", "areas": "3", "records": "4",
    "back": "[", "reload": "r"
  ]

  private let keyboardSections = [
    ["find", "link", "preferences"],
    ["follows", "popular", "areas", "records", "history"],
    ["back"], ["reload"]
  ]

  private func connectKeyboard(_ messenger: FlutterBinaryMessenger) {
    let bridge = FlutterMethodChannel(name: "astra/key_commands", binaryMessenger: messenger)
    commandBridge = bridge
    bridge.setMethodCallHandler { [weak self, weak bridge] call, result in
      guard let self, let bridge, self.commandBridge === bridge,
            call.method == "replace" else { result(FlutterMethodNotImplemented); return }
      guard let rows = call.arguments as? [[String: String]] else { result(false); return }
      var seen = Set<String>()
      let filtered = rows.filter { row in
        guard let name = row["command"], let input = row["input"], self.commands[name] == input,
              let title = row["label"], !title.isEmpty else { return false }
        return seen.insert(name).inserted
      }
      guard rows.count == filtered.count else { result(false); return }
      if self.keyboardRows == filtered { result(true); return }
      self.keyboardRows = filtered
      UIMenuSystem.main.setNeedsRebuild()
      UIMenuSystem.main.setNeedsRevalidate()
      result(true)
    }
  }

  override func buildMenu(with builder: UIMenuBuilder) {
    super.buildMenu(with: builder)
    guard builder.system == .main, !keyboardRows.isEmpty else { return }
    let sections = keyboardSections.enumerated().compactMap { index, names -> UIMenu? in
      let items = names.compactMap { name -> UIKeyCommand? in
        guard let row = self.keyboardRows.first(where: { $0["command"] == name }),
              let key = row["input"], let title = row["label"] else { return nil }
        let command = UIKeyCommand(title: title, action: #selector(activateAstraCommand(_:)),
                                   input: key, modifierFlags: .command, propertyList: ["session": self.keyboardSession, "command": name])
        command.discoverabilityTitle = title
        // Flutter omits the room command while an editable field has focus.
        if #available(iOS 15.0, *), name == "reload" { command.wantsPriorityOverSystemBehavior = true }
        return command
      }
      guard !items.isEmpty else { return nil }
      return UIMenu(title: "", identifier: UIMenu.Identifier("astra.keyboard." + String(index)),
                    options: .displayInline, children: items)
    }
    let menu = UIMenu(title: "PureLive Astra", identifier: UIMenu.Identifier("astra.keyboard"), children: sections)
    if builder.menu(for: .window) != nil {
      builder.insertSibling(menu, beforeMenu: .window)
    } else {
      builder.insertChild(menu, atEndOfMenu: .root)
    }
  }

  override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
    if action == #selector(activateAstraCommand(_:)) {
      guard commandBridge != nil else { return false }
      guard let key = sender as? UIKeyCommand else { return !keyboardRows.isEmpty }
      guard let data = key.propertyList as? [String: String], data["session"] == keyboardSession,
            let name = data["command"] else { return false }
      return keyboardRows.contains { $0["command"] == name && $0["input"] == key.input }
    }
    return super.canPerformAction(action, withSender: sender)
  }

  @objc private func activateAstraCommand(_ sender: UIKeyCommand) {
    guard let data = sender.propertyList as? [String: String], data["session"] == keyboardSession,
          let action = data["command"],
          keyboardRows.contains(where: { $0["command"] == action }) else { return }
    commandBridge?.invokeMethod("activate", arguments: action)
  }

  private var screenControls: ScreenControls?
  private var playbackControls: ListeningControls?
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    // Texture numbers are allocated per engine. A late frame or unregister
    // from a retiring engine must never target its successor's controller.
    playbackControls = nil
    screenControls?.detach()
    screenControls = nil
    intake?.setMethodCallHandler(nil)
    intake = nil
    shareReady = false
    commandBridge?.setMethodCallHandler(nil)
    commandBridge = nil
    keyboardSession = UUID().uuidString
    if !keyboardRows.isEmpty {
      keyboardRows.removeAll()
      UIMenuSystem.main.setNeedsRebuild()
    }
    let frames = AstraVideoFrames()
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AstraKeyboard") {
      connectKeyboard(registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AstraRecording") {
      let playbackPcm = RecordingPcm()
      FlutterMethodChannel(name: "astra/playback-pcm", binaryMessenger: registrar.messenger())
        .setMethodCallHandler(playbackPcm.handle)
      let recordingPcm = RecordingPcm()
      FlutterMethodChannel(name: "astra/recording-pcm", binaryMessenger: registrar.messenger())
        .setMethodCallHandler(recordingPcm.handle)
      FlutterMethodChannel(name: "astra/recording", binaryMessenger: registrar.messenger())
        .setMethodCallHandler(RecordingExport.handle)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AstraControls") {
      let controls = ScreenControls(registrar: registrar)
      screenControls = controls
      FlutterEventChannel(name: "astra/thermal", binaryMessenger: registrar.messenger())
        .setStreamHandler(ThermalEvents())
      FlutterMethodChannel(name: "astra/controls", binaryMessenger: registrar.messenger())
        .setMethodCallHandler { [weak controls] call, result in
          if call.method == "availableModelBytes" {
            result(availableModelBytes(call.arguments))
            return
          }
          guard let controls else { result(nil); return }
          controls.handle(call, result: result)
        }
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AstraMediaControls") {
      let channel = FlutterMethodChannel(name: "astra/window", binaryMessenger: registrar.messenger())
      let picture = AstraPicture(frames: frames, channel: channel)
      registrar.register(picture, withId: "astra/picture")
      playbackControls = ListeningControls(channel: channel, picture: picture)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AstraRoomInbox") {
      let worker = inboxQueue
      let receiver = FlutterMethodChannel(name: "astra/intake", binaryMessenger: registrar.messenger())
      intake = receiver
      receiver.setMethodCallHandler { [weak self, weak receiver] call, result in
          guard let self, let receiver, self.intake === receiver else {
            result(FlutterError(code: "room_inbox_closed", message: nil, details: nil))
            return
          }
          let method = call.method
          if method == "readyShares" {
            let pending = self.launchShares
            self.launchShares.removeAll()
            self.shareReady = true
            result(pending)
            return
          }
          if method == "takeShortcut" {
            let item = self.nextEntry
            self.nextEntry = nil
            result(item)
            return
          }
          if method == "setShortcuts" {
            let payload = call.arguments as? [String:Any]
            guard let rows = (payload?["rooms"] ?? call.arguments) as? [[String:String]] else {
              result(false)
              return
            }
            let labels = payload?["labels"] as? [String:String] ?? [:]
            self.shortcuts(rows, labels: labels)
            result(true)
            return
          }
          let id = call.arguments as? String
          guard method == "peek" || method == "acknowledge" || method == "readDocument" else {
            result(FlutterMethodNotImplemented)
            return
          }
          func integer(_ argument: Any?) -> Int? {
            guard let number = argument as? NSNumber,
                  ["i", "q", "l", "I", "Q", "L"].contains(String(cString: number.objCType))
            else { return nil }
            return Int(number.stringValue)
          }
          let fields = call.arguments as? [String: Any]
          let document = fields?["id"] as? String
          let offset = integer(fields?["offset"])
          let length = integer(fields?["length"])
          let finish: (Any?) -> Void = { [weak self, weak receiver] value in
            DispatchQueue.main.async {
              guard let self, let receiver, self.intake === receiver else {
                result(FlutterError(code: "room_inbox_closed", message: nil, details: nil))
                return
              }
              result(value)
            }
          }
          worker.async {
            do {
              if method == "peek" {
                let item = try SharedRoomInbox.next()?.envelope
                finish(item)
              } else if method == "readDocument" {
                guard let document, let offset, let length else { throw SharedRoomInbox.InboxError.invalid }
                let bytes = try SharedRoomInbox.readDocument(document, offset: offset, length: length)
                finish(FlutterStandardTypedData(bytes: bytes))
              } else {
                let removed = try SharedRoomInbox.acknowledge(id ?? "")
                finish(removed)
              }
            } catch {
              if method == "acknowledge" { finish(false); return }
              finish(FlutterError(code: "room_inbox", message: "Share not available", details: nil))
            }
          }
        }
    }
    AstraRegisterClientPlugins(engineBridge.pluginRegistry, frames)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AstraRoomSharing") {
      FlutterMethodChannel(name: "astra/host", binaryMessenger: registrar.messenger())
        .setMethodCallHandler { call, result in
          let item: Any
          let fields = call.arguments as? [String: Any] ?? [:]
          if call.method == "sharePublicRoom" {
            guard let text = fields["text"] as? String, !text.isEmpty, text.utf8.count <= 8192 else {
              result(false); return
            }
            item = text
          } else if call.method == "shareFrame" {
            guard let data = call.arguments as? FlutterStandardTypedData, let image = UIImage(data: data.data)
            else { result(false); return }
            item = image
          } else { result(FlutterMethodNotImplemented); return }
          guard let presenter = activePresenter(registrar), let view = presenter.viewIfLoaded,
                !view.bounds.isEmpty else { result(false); return }
          let sheet = UIActivityViewController(activityItems: [item], applicationActivities: nil)
          if let popover = sheet.popoverPresentationController {
            func point(_ name: String) -> CGFloat {
              CGFloat((fields[name] as? NSNumber)?.doubleValue ?? 0)
            }
            let button = CGRect(x: point("x"), y: point("y"),
                                width: point("width"), height: point("height")).intersection(view.bounds)
            popover.sourceView = view
            popover.sourceRect = button.isEmpty
              ? CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
              : button
          }
          presenter.present(sheet, animated: true)
          result(sheet.presentingViewController != nil)
        }
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AstraFiles") {
      let recordings = RecordingDocuments()
      FlutterMethodChannel(name: "astra/files", binaryMessenger: registrar.messenger())
        .setMethodCallHandler { call, result in
          if call.method == "exportRecording" {
            recordings.save(call.arguments, registrar: registrar, result: result)
            return
          }
          guard call.method == "export", let path = call.arguments as? String,
                let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
          else { result(FlutterMethodNotImplemented); return }
          let file = URL(fileURLWithPath: path).resolvingSymlinksInPath()
          let root = base.appendingPathComponent("astra-v1/updates").resolvingSymlinksInPath()
          guard file.path.hasPrefix(root.path + "/"), file.pathExtension.lowercased() == "ipa",
                (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                FileManager.default.isReadableFile(atPath: file.path)
          else { result(FlutterError(code: "archive", message: "更新包暂不可用", details: nil)); return }
          recordings.present(file, registrar: registrar, result: result)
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
  private let registrar: FlutterPluginRegistrar
  private var previous: CGFloat?
  private var changed: CGFloat?
  private weak var screen: UIScreen?
  private var suspended: (baseline: CGFloat, requested: CGFloat)?
  private var pendingResume = false
  private var volumeView: MPVolumeView?
  private var volumeRevision = 0
  private var routeObserver: NSObjectProtocol?

  init(registrar: FlutterPluginRegistrar) {
    self.registrar = registrar
    super.init()
    let center = NotificationCenter.default
    for name in [UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification] {
      center.addObserver(self, selector: #selector(suspend), name: name, object: nil)
    }
    center.addObserver(self, selector: #selector(becameActive),
                       name: UIApplication.didBecomeActiveNotification, object: nil)
    routeObserver = center.addObserver(forName: AVAudioSession.routeChangeNotification,
                                      object: nil, queue: .main) { [weak self] _ in
      self?.discardVolumeView()
    }
  }

  func detach() {
    NotificationCenter.default.removeObserver(self)
    if let routeObserver { NotificationCenter.default.removeObserver(routeObserver) }
    routeObserver = nil
    reset()
  }

  private var window: UIWindow? {
    guard let host = registrar.viewController?.viewIfLoaded?.window, !host.isHidden,
          host.windowScene?.activationState == .foregroundActive else { return nil }
    return host
  }

  private func discardVolumeView() {
    volumeRevision &+= 1
    volumeView?.removeFromSuperview()
    volumeView = nil
  }

  @objc private func suspend() {
    pendingResume = false
    discardVolumeView()
    // Native and Flutter lifecycle events may both deliver this transition.
    guard let before = previous, let last = changed else { return }
    previous = nil
    changed = nil
    if let target = screen, abs(target.brightness - last) < 0.02 {
      target.brightness = before
      suspended = (target.brightness, last)
    } else {
      suspended = nil
    }
  }

  private func reset() {
    suspend()
    suspended = nil
    screen = nil
  }

  @objc private func becameActive() {
    guard pendingResume, let target = window?.windowScene?.screen else { return }
    pendingResume = false
    let saved = suspended
    suspended = nil
    // Control Center or another app may have taken ownership in between.
    guard let saved, target === screen, abs(target.brightness - saved.baseline) < 0.02 else { return }
    previous = target.brightness
    target.brightness = saved.requested
    changed = target.brightness
  }

  private func setVolume(_ value: Double, result: @escaping FlutterResult) {
    guard let host = window else { result(nil); return }
    if volumeView?.window !== host {
      discardVolumeView()
      let view = MPVolumeView(frame: CGRect(x: -240, y: 0, width: 220, height: 44))
      view.accessibilityElementsHidden = true
      host.addSubview(view)
      volumeView = view
    }
    guard let view = volumeView else { result(nil); return }
    volumeRevision &+= 1
    let revision = volumeRevision
    // On first attachment the system can populate its slider on the next
    // run-loop turn. A route switch must not write to the new output.
    DispatchQueue.main.async { [weak self, weak host, weak view] in
      guard let self, let host, let view, self.volumeRevision == revision,
            self.window === host, self.volumeView === view, view.window === host else {
        result(nil)
        return
      }
      view.layoutIfNeeded()
      guard let slider = view.subviews.compactMap({ $0 as? UISlider }).first,
            slider.isEnabled else { result(nil); return }
      slider.setValue(Float(value), animated: false)
      slider.sendActions(for: .valueChanged)
      slider.sendActions(for: .touchUpInside)
      result(Double(slider.value))
    }
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let raw = (call.arguments as? NSNumber)?.doubleValue
    let value = raw.flatMap { $0.isFinite ? min(1.0, max(0.0, $0)) : nil }
    switch call.method {
    case "reset":
      reset()
      result(nil)
    case "suspendBrightness":
      suspend()
      result(nil)
    case "resumeBrightness":
      pendingResume = suspended != nil
      becameActive()
      result(nil)
    case "brightness":
      guard let target = window?.windowScene?.screen else { result(nil); return }
      if let value {
        if screen !== target { reset() }
        suspended = nil
        pendingResume = false
        if previous == nil || changed.map({ abs(target.brightness - $0) >= 0.02 }) == true {
          previous = target.brightness
        }
        screen = target
        target.brightness = CGFloat(max(0.02, value))
        changed = target.brightness
      }
      result(Double(target.brightness))
    case "volume":
      guard let value else { result(Double(AVAudioSession.sharedInstance().outputVolume)); return }
      setVolume(value, result: result)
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

/// Retain the application's hold on the take while Files is copying it.
// Always present on the Flutter window that initiated the action. Do not
// stack share, account sign-in or document pickers on top of one another.
private func activePresenter(_ registrar: FlutterPluginRegistrar) -> UIViewController? {
  guard let host = registrar.viewController, let window = host.viewIfLoaded?.window,
        !window.isHidden, window.windowScene?.activationState == .foregroundActive,
        host.presentedViewController == nil, !host.isBeingPresented, !host.isBeingDismissed,
        host.transitionCoordinator == nil else { return nil }
  return host
}

/// A presented or dismissed picker is not confirmation that the file was saved.
private final class RecordingDocuments: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
  private var pending: FlutterResult?
  private weak var active: UIDocumentPickerViewController?

  func save(_ arguments: Any?, registrar: FlutterPluginRegistrar, result: @escaping FlutterResult) {
    guard pending == nil else {
      result(FlutterError(code: "busy", message: "正在导出其他文件", details: nil))
      return
    }
    let manager = FileManager.default
    guard let path = arguments as? String,
          let support = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
    else { result(FlutterError(code: "archive", message: "录制位置无效", details: nil)); return }
    let original = URL(fileURLWithPath: path).standardizedFileURL
    let file = original.resolvingSymlinksInPath()
    let folder = support.appendingPathComponent("astra-v1/recordings").resolvingSymlinksInPath()
    let allowed = "^[0-9]+[.]((flv|ts|mp4|mkv|aac|webm|m4a|mp3)([.]part)?|xml|jsonl)$"
    guard file.path.hasPrefix(folder.path + "/"),
          file.lastPathComponent == original.lastPathComponent,
          file.lastPathComponent.range(of: allowed, options: .regularExpression) != nil,
          (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
          manager.isReadableFile(atPath: file.path)
    else { result(FlutterError(code: "archive", message: "录制文件暂不可用", details: nil)); return }
    present(file, registrar: registrar, result: result)
  }

  func present(_ file: URL, registrar: FlutterPluginRegistrar, result: @escaping FlutterResult) {
    guard pending == nil, let host = activePresenter(registrar) else {
      result(FlutterError(code: "presenting", message: "请先关闭当前系统面板", details: nil))
      return
    }
    let picker = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
    picker.delegate = self
    pending = result
    active = picker
    host.present(picker, animated: true)
    guard picker.presentingViewController != nil else {
      pending = nil
      active = nil
      result(FlutterError(code: "present", message: "打开系统导出面板失败", details: nil))
      return
    }
    picker.presentationController?.delegate = self
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    if controller === active { finish(!urls.isEmpty) }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    if controller === active { finish(false) }
  }

  func presentationControllerDidDismiss(_ controller: UIPresentationController) {
    if controller.presentedViewController === active { finish(false) }
  }

  private func finish(_ saved: Bool) {
    let callback = pending
    pending = nil
    active = nil
    callback?(saved)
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
    let stage = to.deletingLastPathComponent()
    let take = from.lastPathComponent.prefix(while: { $0.isNumber })
    guard from.path.hasPrefix(root.path + "/"), !take.isEmpty,
          stage.deletingLastPathComponent().path == from.deletingLastPathComponent().path,
          stage.lastPathComponent.range(of: "^[.]mux-[a-zA-Z0-9_-]+$", options: .regularExpression) != nil,
          to.lastPathComponent.hasPrefix(String(take) + ".repack-"),
          to.lastPathComponent.range(of: "^[0-9]+[.]repack-[0-9]+[.]mp4$", options: .regularExpression) != nil,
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

private final class ListeningControls: NSObject {
  private let channel: FlutterMethodChannel
  private var owner = 0
  private var playing = false
  private var handlers: [(MPRemoteCommand, Any)] = []
  private var canGoBack = false
  private var canGoForward = false
  private var commandVersion: UInt64 = 0
  private var trackLength: Double = 0
  private var artworkRevision: Int64 = 0
  private var artwork: MPMediaItemArtwork?
  private var clockStamp: TimeInterval = 0
  private var options: AVAudioSession.CategoryOptions?
  private var activated = false
  private var playbackReady = false

  private let picture: AstraPicture

  init(channel: FlutterMethodChannel, picture: AstraPicture) {
    self.channel = channel
    self.picture = picture
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(false); return }
      switch call.method {
      case "artwork":
        guard let fields = call.arguments as? [String: Any],
              let id = fields["id"] as? Int, id > 0, id == self.owner,
              let revision = fields["revision"] as? NSNumber,
              revision.int64Value == self.artworkRevision, !self.handlers.isEmpty,
              let bytes = fields["image"] as? FlutterStandardTypedData,
              !bytes.data.isEmpty, bytes.data.count <= 524288,
              let image = UIImage(data: bytes.data),
              image.size.width > 0, image.size.height > 0,
              image.size.width <= 256, image.size.height <= 256,
              var entry = MPNowPlayingInfoCenter.default().nowPlayingInfo else {
          result(false)
          return
        }
        let art = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        self.artwork = art
        entry[MPMediaItemPropertyArtwork] = art
        // Assigning the dictionary resets the system extrapolation origin.
        // Advance from the latest accepted sample, never the original cover request.
        let now = ProcessInfo.processInfo.systemUptime
        if self.playing, self.interruptedOwner == nil, self.trackLength > 0,
           let offset = entry[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? NSNumber,
           let rate = entry[MPNowPlayingInfoPropertyPlaybackRate] as? NSNumber {
          let elapsed = max(0, now - self.clockStamp) * rate.doubleValue
          entry[MPNowPlayingInfoPropertyElapsedPlaybackTime] = min(self.trackLength, offset.doubleValue + elapsed)
        }
        self.clockStamp = now
        MPNowPlayingInfoCenter.default().nowPlayingInfo = entry
        result(true)
        return
      case "pipSupported":
        result(AstraPicture.supported)
        return
      case "auto":
        if let fields = call.arguments as? [String: Any],
           let id = fields["id"] as? Int, let enabled = fields["enabled"] as? Bool {
          let texture = (fields["texture"] as? NSNumber)?.int64Value ?? -1
          self.picture.setAutomatic(enabled, owner: id, texture: texture)
        } else if let enabled = call.arguments as? Bool {
          self.picture.setAutomatic(enabled)
        }
        result(nil)
        return
      case "enter":
        guard let fields = call.arguments as? [String: Any],
              let id = fields["id"] as? Int,
              let texture = fields["texture"] as? NSNumber else { result(false); return }
        self.picture.enter(owner: id, texture: texture.int64Value, result: result)
        return
      default: break
      }
      guard call.method == "playback",
            let fields = call.arguments as? [String: Any],
            let id = fields["id"] as? Int else { result(FlutterMethodNotImplemented); return }
      let active = fields["playing"] as? Bool == true
      let texture = (fields["texture"] as? NSNumber)?.int64Value ?? -1
      let automatic = fields["auto"] as? Bool
      if fields["pictureOnly"] as? Bool == true {
        // A late texture or a replacement UIView carries the last clock
        // sample, not a new position. Keep the current lock screen timeline
        // and audio interruption state intact on this surface-only update.
        guard id > 0, id == self.owner, active == self.playing else { result(false); return }
        if self.playbackReady {
          self.picture.update(owner: id, texture: texture, playing: active, automatic: automatic)
          result(true)
          return
        }
      }
      let background = fields["background"] as? Bool == true
      let mixing = fields["mixing"] as? Bool == true
      let music = fields["queue"] as? Bool == true
      let timed = music || (fields["timed"] as? Bool == true)
      let revision = (fields["artworkRevision"] as? NSNumber)?.int64Value ?? 0
      if id != self.owner || self.artworkRevision != revision || !background || mixing {
        self.artwork = nil
      }
      self.artworkRevision = revision
      let ready = self.update(id: id, active: active, background: background, mixing: mixing,
          title: fields["title"] as? String ?? "PureLive",
          subtitle: fields["subtitle"] as? String ?? "",
          live: fields["live"] as? Bool ?? true,
          timed: timed,
          previous: timed && (fields["previous"] as? Bool ?? music),
          next: timed && (fields["next"] as? Bool ?? music),
          rate: (fields["rate"] as? NSNumber)?.doubleValue ?? 1,
          elapsed: (fields["positionMs"] as? NSNumber)?.doubleValue ?? 0,
          length: (fields["lengthMs"] as? NSNumber)?.doubleValue ?? 0)
      self.playbackReady = id > 0 && ready
      self.picture.update(owner: id, texture: ready ? texture : -1, playing: active,
                          automatic: automatic)
      if id == 0 { self.releaseAudio() }
      result(ready)
    }
  }

  // Bind each observer to a concrete playback. A notification queued before
  // a track change must never be delivered to the replacement decoder.
  private var observers: [NSObjectProtocol] = []
  private var interruptedOwner: Int?

  private func detachAudio() {
    for token in observers { NotificationCenter.default.removeObserver(token) }
    observers.removeAll()
    interruptedOwner = nil
  }

  private func watchAudio(id: Int) {
    detachAudio()
    guard id > 0 else { return }
    let events = NotificationCenter.default
    let sound = AVAudioSession.sharedInstance()
    observers.append(events.addObserver(forName: AVAudioSession.routeChangeNotification,
        object: sound, queue: .main) { [weak self] notice in
      guard let change = notice.userInfo?[AVAudioSessionRouteChangeReasonKey] as? NSNumber,
            change.uintValue == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
      // Losing headphones cancels pending resumption, even while interrupted.
      self?.send("pause", id: id)
    })
    #if compiler(>=6.4)
    if #available(iOS 27.0, *) {
      observers.append(events.addObserver(forName: AVAudioSession.didBecomeInactiveNotification,
          object: sound, queue: .main) { [weak self] notice in
        guard let context = notice.userInfo?[AVAudioSession.deactivationContextKey]
            as? AVAudioSession.DeactivationContext, case .system = context.source else { return }
        self?.beginInterruption(id)
      })
      observers.append(events.addObserver(forName: AVAudioSession.resumptionRecommendationNotification,
          object: sound, queue: .main) { [weak self] notice in
        guard let context = notice.userInfo?[AVAudioSession.resumptionContextKey]
            as? AVAudioSession.ResumptionContext else { return }
        if case .shouldResume = context.recommendation {
          self?.endInterruption(id, resume: true)
        } else {
          self?.endInterruption(id, resume: false)
        }
      })
      return
    }
    #endif
    observers.append(events.addObserver(forName: AVAudioSession.interruptionNotification,
        object: sound, queue: .main) { [weak self] notice in
      guard let type = notice.userInfo?[AVAudioSessionInterruptionTypeKey] as? NSNumber else { return }
      switch AVAudioSession.InterruptionType(rawValue: type.uintValue) {
      case .began: self?.beginInterruption(id)
      case .ended:
        let raw = notice.userInfo?[AVAudioSessionInterruptionOptionKey] as? NSNumber
        let options = AVAudioSession.InterruptionOptions(rawValue: raw?.uintValue ?? 0)
        self?.endInterruption(id, resume: options.contains(.shouldResume))
      default: break
      }
    })
  }

  private func beginInterruption(_ id: Int) {
    guard owner == id else { return }
    activated = false
    guard playing, interruptedOwner == nil else { return }
    interruptedOwner = id
    channel.invokeMethod("media", arguments: ["id": id, "command": "interrupt"])
  }

  private func endInterruption(_ id: Int, resume: Bool) {
    guard owner == id, interruptedOwner == id else { return }
    interruptedOwner = nil
    guard resume else { send("pause", id: id); return }
    do {
      try AVAudioSession.sharedInstance().setActive(true)
      activated = true
      send("resume", id: id)
    } catch {
      send("pause", id: id)
    }
  }

  // Only the last playback detaching releases our claim. A temporarily
  // paused owner, a PiP transition or a new owner can still need the session.
  private func releaseAudio() {
    defer {
      options = nil
      activated = false
    }
    guard activated, let choice = options else { return }
    let sound = AVAudioSession.sharedInstance()
    guard sound.category == .playback, sound.mode == .moviePlayback,
          sound.categoryOptions == choice else { return }
    try? sound.setActive(false, options: .notifyOthersOnDeactivation)
  }

  private func update(id: Int, active: Bool, background: Bool, mixing: Bool,
                      title: String, subtitle: String, live: Bool, timed: Bool,
                      previous: Bool, next: Bool, rate: Double,
                      elapsed: Double, length: Double) -> Bool {
    let duration = timed && length.isFinite && length > 0 ? length / 1000 : 0
    let speed = rate.isFinite && (0.25...4.0).contains(rate) ? rate : 1.0
    if id != owner || canGoBack != previous || canGoForward != next ||
        (trackLength > 0) != (duration > 0) {
      clearCommands()
    }
    if id != owner { watchAudio(id: id) }
    if active && !playing { interruptedOwner = nil }
    owner = id
    playing = active
    if id == 0 {
      clearCommands()
      return true
    }
    let sound = AVAudioSession.sharedInstance()
    let choice: AVAudioSession.CategoryOptions = mixing ? [.mixWithOthers] : []
    do {
      if options != choice || sound.category != .playback || sound.mode != .moviePlayback ||
          sound.categoryOptions != choice {
        try sound.setCategory(.playback, mode: .moviePlayback, options: choice)
        options = choice
      }
      if active && interruptedOwner == nil {
        try sound.setActive(true)
        activated = true
      }
    } catch {
      clearCommands()
      return false
    }
    guard background && !mixing else {
      clearCommands()
      return true
    }
    trackLength = duration
    canGoBack = previous
    canGoForward = next
    if handlers.isEmpty {
      let commands = MPRemoteCommandCenter.shared()
      install(commands.playCommand, event: "play", id: id)
      install(commands.pauseCommand, event: "pause", id: id)
      install(commands.stopCommand, event: "stop", id: id)
      install(commands.togglePlayPauseCommand, event: "toggle", id: id)
      if previous { install(commands.previousTrackCommand, event: "previous", id: id) }
      if next { install(commands.nextTrackCommand, event: "next", id: id) }
      if duration > 0 { installScrubber(commands.changePlaybackPositionCommand, id: id) }
    }
    var entry: [String: Any] = [
      MPMediaItemPropertyTitle: title,
      MPNowPlayingInfoPropertyIsLiveStream: live,
      MPNowPlayingInfoPropertyPlaybackRate: active ? speed : 0.0
    ]
    if !subtitle.isEmpty { entry[MPMediaItemPropertyArtist] = subtitle }
    if let art = artwork { entry[MPMediaItemPropertyArtwork] = art }
    if duration > 0 && elapsed.isFinite {
      entry[MPMediaItemPropertyPlaybackDuration] = duration
      entry[MPNowPlayingInfoPropertyElapsedPlaybackTime] = min(duration, max(0, elapsed / 1000))
    }
    clockStamp = ProcessInfo.processInfo.systemUptime
    MPNowPlayingInfoCenter.default().nowPlayingInfo = entry
    return true
  }

  private func installScrubber(_ command: MPChangePlaybackPositionCommand, id: Int) {
    let version = commandVersion
    let handle = command.addTarget { [weak self] event in
      guard let seconds = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime,
            seconds.isFinite, seconds >= 0 else { return .commandFailed }
      DispatchQueue.main.async {
        guard let self = self, self.owner == id, id > 0, self.commandVersion == version,
              self.trackLength > 0, seconds <= self.trackLength else { return }
        self.channel.invokeMethod("media", arguments: [
          "id": id, "command": "seek", "positionMs": Int64((seconds * 1000).rounded())
        ])
      }
      return .success
    }
    handlers.append((command, handle))
  }

  private func install(_ command: MPRemoteCommand, event: String, id: Int) {
    let version = commandVersion
    let handle = command.addTarget { [weak self] _ in
      DispatchQueue.main.async {
        guard let self = self, self.commandVersion == version else { return }
        self.send(event, id: id)
      }
      return .success
    }
    handlers.append((command, handle))
  }

  private func send(_ event: String, id: Int) {
    guard owner == id && id > 0 else { return }
    interruptedOwner = nil
    let action = event == "toggle" ? (playing ? "pause" : "play") : event
    channel.invokeMethod("media", arguments: ["id": id, "command": action])
  }

  private func clearCommands() {
    commandVersion &+= 1
    canGoBack = false
    canGoForward = false
    trackLength = 0
    if handlers.isEmpty { return }
    for (command, handle) in handlers { command.removeTarget(handle) }
    handlers.removeAll()
    MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
  }

  deinit {
    detachAudio()
    channel.setMethodCallHandler(nil)
    clearCommands()
    picture.invalidate()
    releaseAudio()
  }
}
